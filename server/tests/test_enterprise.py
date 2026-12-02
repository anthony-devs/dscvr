"""Organisation features: audit, roles, settings, usage, invoices, API keys, export, invites."""
from __future__ import annotations

import os
import sys
from unittest import mock

import pytest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import audit  # noqa: E402
import enterprise  # noqa: E402
import orgs  # noqa: E402
from fakefs import FakeDB  # noqa: E402


@pytest.fixture()
def db():
    fake = FakeDB()
    with mock.patch.object(orgs, "get_firestore_client", return_value=fake), \
         mock.patch.object(enterprise, "get_firestore_client", return_value=fake), \
         mock.patch.object(audit, "get_firestore_client", return_value=fake):
        orgs._user_cache.clear()
        orgs._settings_cache.clear()
        yield fake


def _team(db):
    """Ada owns the org, Bo is a member, Cy is a viewer."""
    org = orgs.create_org("ada", "Acme Labs", "ada@acme.com", "Ada")
    db.document("users/ada").set({"email": "ada@acme.com", "displayName": "Ada"}, merge=True)
    for uid, name, email in (("bo", "Bo", "bo@acme.com"), ("cy", "Cy", "cy@acme.com")):
        db.document(f"users/{uid}").set({"email": email, "displayName": name})
        orgs.join_org(uid, db.document(f"orgs/{org['id']}").get().to_dict()["inviteCode"], email, name)
    orgs._user_cache.clear()
    orgs.set_role("ada", "cy", "viewer")
    orgs._user_cache.clear()
    return org["id"]


def test_audit_records_admin_actions_and_csv_is_safe(db):
    oid = _team(db)
    orgs.set_role("ada", "bo", "admin")
    rows = audit.recent(oid, 50)
    actions = [r["action"] for r in rows]
    assert {"org.created", "member.joined", "member.role"} <= set(actions)
    role = next(r for r in rows if r["action"] == "member.role" and r["meta"].get("role") == "admin")
    assert role["target"] == "bo@acme.com" and role["meta"]["was"] == "member" and role["label"] == "Changed a member's role"
    rows.append({"ts": "t", "actor": "x", "actorName": "=HYPERLINK(\"evil\")", "label": "l", "action": "a", "target": "", "meta": {}})
    out = audit.to_csv(rows)
    assert out.splitlines()[0].startswith("time (UTC)")
    assert "'=HYPERLINK" in out and ",=HYPERLINK" not in out


def test_owner_cannot_be_removed_or_demoted(db):
    oid = _team(db)
    orgs.set_role("ada", "bo", "admin")
    orgs._user_cache.clear()
    with pytest.raises(orgs.OrgError) as e:
        orgs.remove_member("bo", "ada")
    assert e.value.status == 403
    with pytest.raises(orgs.OrgError):
        orgs.set_role("bo", "ada", "member")
    with pytest.raises(orgs.OrgError):
        orgs.set_role("ada", "bo", "owner")


def test_members_cannot_use_admin_endpoints(db):
    _team(db)
    for fn in (lambda: enterprise.update_settings("bo", {"aiEnabled": False}), lambda: enterprise.audit_log("bo"),
               lambda: enterprise.usage_report("bo"), lambda: enterprise.create_api_key("bo", "mine")):
        with pytest.raises(orgs.OrgError) as e:
            fn()
        assert e.value.status == 403


def test_viewer_and_ai_switch_block_pinda_but_not_other_members(db):
    oid = _team(db)
    assert orgs.check_allowance("bo") is None
    assert orgs.check_allowance("cy")["code"] == "org_viewer"
    enterprise.update_settings("ada", {"aiEnabled": False})
    assert orgs.check_allowance("bo")["code"] == "org_ai_off"
    enterprise.update_settings("ada", {"aiEnabled": True})
    assert orgs.check_allowance("bo") is None


def test_domain_allowlist_blocks_joining_and_invites(db):
    org = orgs.create_org("ada", "Acme Labs", "ada@acme.com", "Ada")
    code = db.document(f"orgs/{org['id']}").get().to_dict()["inviteCode"]
    enterprise.update_settings("ada", {"domainAllowlist": "@Acme.com, acme.co.uk"})
    assert orgs.org_settings(org["id"], fresh=True)["domainAllowlist"] == ["acme.com", "acme.co.uk"]
    with pytest.raises(orgs.OrgError) as e:
        orgs.join_org("eve", code, "eve@gmail.com", "Eve")
    assert e.value.status == 403 and "@acme.com" in str(e.value)
    orgs.join_org("bo", code, "Bo@ACME.com", "Bo")
    with pytest.raises(orgs.OrgError):
        enterprise.update_settings("ada", {"domainAllowlist": "not a domain"})


def test_settings_validation(db):
    _team(db)
    for bad in ({"retentionDays": 7}, {"slackWebhook": "https://evil.example/hook"}, {"billing": {"billingEmail": "nope"}}, {}):
        with pytest.raises(orgs.OrgError):
            enterprise.update_settings("ada", bad)
    hook = "https://hooks.slack.com/services/T00000000/B00000000/" + "x" * 24
    out = enterprise.update_settings("ada", {"slackWebhook": hook, "billing": {"companyName": "Acme Ltd", "taxId": "NG123"}})
    assert out["settings"]["slackConnected"] is True and out["settings"]["billing"]["companyName"] == "Acme Ltd"
    assert "slackWebhook" not in out["settings"]  # the address itself is never sent back
    out = enterprise.update_settings("ada", {"slackWebhook": ""})
    assert out["settings"]["slackConnected"] is False
    log = [r for r in audit.recent(next(iter(o for o in orgs.user_profile("ada", fresh=True)["orgId"])) if False else orgs.user_profile("ada")["orgId"], 50)
           if r["action"] == "settings.updated"]
    assert log and all("hooks.slack.com" not in r["target"] for r in log)


def test_retention_purges_old_audit_lines(db):
    oid = _team(db)
    from datetime import datetime, timedelta, timezone
    db.document(f"orgs/{oid}/audit/old").set({"ts": datetime.now(timezone.utc) - timedelta(days=200), "action": "member.role", "actor": "ada"})
    assert audit.purge(oid, 0) == 0
    assert audit.purge(oid, 90) == 1
    assert not db.document(f"orgs/{oid}/audit/old").get().exists


def test_usage_report_per_member(db):
    oid = _team(db)
    day = orgs._today()
    db.document(f"orgs/{oid}/usage/{day}").set({
        "seats": {"ada": True, "bo": True}, "inputTokens": 2_000_000, "outputTokens": 100_000, "requests": 12, "apiRequests": 3,
        "byFeature": {"pinda": 10, "study": 2},
        "byUser": {"bo": {"requests": 10, "inputTokens": 1_500_000, "outputTokens": 80_000},
                   "ada": {"requests": 2, "inputTokens": 500_000, "outputTokens": 20_000}}})
    rep = enterprise.usage_report("ada")
    assert rep["members"][0]["uid"] == "bo" and rep["members"][0]["requests"] == 10
    bo = rep["members"][0]
    assert bo["aiCostUsd"] == round(1.5 * orgs.AI_INPUT_PER_M_USD + 0.08 * orgs.AI_OUTPUT_PER_M_USD, 2)
    assert rep["apiRequests"] == 3 and rep["byFeature"]["pinda"] == 10
    assert rep["totals"]["requests"] == 12 and rep["totals"]["activeMembers"] == 2
    csv_text = enterprise.usage_csv("ada")
    assert "bo@acme.com" in csv_text and csv_text.splitlines()[0].startswith("name,email")
    assert any(r["action"] == "export.usage" for r in audit.recent(oid, 20))


def test_invoice_pdf(db):
    oid = _team(db)
    enterprise.update_settings("ada", {"billing": {"companyName": "Acme Ltd <script>", "taxId": "NG-1", "address": "1 Main St"}})
    db.document(f"orgs/{oid}/usage/2026-10-05").set({"seats": {"ada": True}, "inputTokens": 1_000_000, "outputTokens": 0, "requests": 1})
    pdf, number = enterprise.invoice_pdf("ada", "2026-10")
    assert pdf.startswith(b"%PDF") and len(pdf) > 1500 and number.startswith("DSCVR-202610-")
    with pytest.raises(orgs.OrgError) as e:
        enterprise.invoice_pdf("ada", "2025-01")
    assert e.value.status == 404
    with pytest.raises(orgs.OrgError):
        enterprise.invoice_pdf("ada", "bad")


def test_api_key_lifecycle(db):
    _team(db)
    k = enterprise.create_api_key("ada", "CI search")
    assert k["key"].startswith("dsk_") and len(k["key"]) > 40
    stored = db.docs[f"api_keys/{enterprise._hash(k['key'])}"]
    assert k["key"] not in str(stored)  # only the hash is stored
    listed = enterprise.list_api_keys("ada")
    assert len(listed) == 1 and listed[0]["prefix"] == k["prefix"] and "key" not in listed[0]
    assert enterprise.lookup_api_key(k["key"])["name"] == "CI search"
    assert enterprise.lookup_api_key("dsk_" + "z" * 43) is None and enterprise.lookup_api_key("nope") is None
    enterprise.revoke_api_key("ada", k["id"])
    assert enterprise.lookup_api_key(k["key"]) is None
    with pytest.raises(orgs.OrgError):
        enterprise.revoke_api_key("ada", "doesnotexist")
    with pytest.raises(orgs.OrgError):
        enterprise.create_api_key("ada", "x")
    for i in range(enterprise.MAX_KEYS):
        enterprise.create_api_key("ada", f"key {i}")
    with pytest.raises(orgs.OrgError):
        enterprise.create_api_key("ada", "one too many")


def test_public_api_requires_a_live_key(db):
    import publicapi
    from flask import Flask
    app = Flask(__name__)
    app.register_blueprint(publicapi.bp)
    _team(db)
    k = enterprise.create_api_key("ada", "test key")["key"]
    c = app.test_client()
    assert c.get("/v1/me").status_code == 401
    assert c.get("/v1/me", headers={"Authorization": "Bearer dsk_short"}).status_code == 401
    ok = c.get("/v1/me", headers={"Authorization": f"Bearer {k}"})
    assert ok.status_code == 200 and ok.get_json()["key"] == "test key"
    assert c.get("/v1/search", headers={"Authorization": f"Bearer {k}"}).status_code == 400
    assert c.get("/v1/search?q=x&source=bad", headers={"Authorization": f"Bearer {k}"}).status_code == 400
    papers = [{"title": "Database Systems", "source": "openstax"}]
    with mock.patch.object(publicapi.sources, "search_pool", return_value={"papers": papers}):
        r = c.get("/v1/search?q=databases&source=learn", headers={"Authorization": f"Bearer {k}"})
    assert r.status_code == 200 and r.get_json()["results"] == papers and r.get_json()["total"] == 1
    enterprise.revoke_api_key("ada", enterprise.list_api_keys("ada")[0]["id"])
    assert c.get("/v1/me", headers={"Authorization": f"Bearer {k}"}).status_code == 401
    today = db.docs[f"orgs/{orgs.user_profile('ada')['orgId']}/usage/{orgs._today()}"]
    assert today["apiRequests"] >= 3


def test_export_has_data_and_leaves_secrets_out(db):
    db.document("users/ada").set({"email": "ada@x.com", "displayName": "Ada", "paystack": {"subscriptionCode": "SUB_1", "plan": "pro"},
                                  "extensionToken": "abc"})
    db.document("users/ada/categories/c1").set({"name": "Databases"})
    db.document("users/ada/categories/c1/materials/m1").set({"title": "Normalization notes"})
    db.document("shares/s1").set({"ownerId": "ada", "title": "Notes"})
    db.document("shares/s2").set({"ownerId": "someone-else"})
    data = enterprise.export_user("ada")
    assert data["format"] == "dscvr-export-v1" and data["profile"]["email"] == "ada@x.com"
    assert data["profile"]["extensionToken"] == "<removed>" and data["profile"]["paystack"]["subscriptionCode"] == "<removed>"
    cats = data["collections"]["categories"]
    assert cats[0]["data"]["name"] == "Databases" and cats[0]["collections"]["materials"][0]["data"]["title"] == "Normalization notes"
    assert [s["id"] for s in data["sharedLinks"]] == ["s1"]
    assert b"SUB_1" not in enterprise.export_json("ada")


def test_invites_skip_bad_and_outside_domain(db):
    _team(db)
    enterprise.update_settings("ada", {"domainAllowlist": "acme.com"})
    sent = []
    with mock.patch("mailer.configured", return_value=True), mock.patch("mailer.send_invite", side_effect=lambda *a: sent.append(a[0])):
        out = enterprise.invite_by_email("ada", "new@acme.com, other@gmail.com, nonsense, new@acme.com")
    assert out["sent"] == ["new@acme.com"] and sent == ["new@acme.com"]
    assert {s["email"] for s in out["skipped"]} == {"other@gmail.com", "nonsense"}
    with mock.patch("mailer.configured", return_value=False), pytest.raises(orgs.OrgError) as e:
        enterprise.invite_by_email("ada", "a@acme.com")
    assert e.value.status == 503
    with pytest.raises(orgs.OrgError):
        enterprise.invite_by_email("ada", [f"p{i}@acme.com" for i in range(21)])


def test_slack_only_posts_to_slack(db):
    oid = _team(db)
    hook = "https://hooks.slack.com/services/T00000000/B00000000/" + "y" * 24
    with mock.patch.object(enterprise.requests, "post") as post:
        assert enterprise.slack(oid, "hi") is False and not post.called
        enterprise.update_settings("ada", {"slackWebhook": hook})
        post.return_value.ok = True
        assert enterprise.slack(oid, "hi") is True
        assert post.call_args[0][0] == hook
    db.document(f"orgs/{oid}").update({"settings.slackWebhook": "https://evil.example/x"})
    orgs.forget_settings(oid)
    with mock.patch.object(enterprise.requests, "post") as post:
        assert enterprise.slack(oid, "hi") is False and not post.called


def test_weekly_digest_text_and_run(db):
    oid = _team(db)
    day = orgs._today()
    db.document(f"orgs/{oid}/usage/{day}").set({"seats": {"ada": True, "bo": True}, "requests": 5, "inputTokens": 400_000, "outputTokens": 100_000,
                                                "byFeature": {"pinda": 4, "study": 1}})
    w = enterprise._week(oid)
    assert w["active"] == 2 and w["requests"] == 5 and w["top"][0] == "pinda"
    text = enterprise.weekly_digest_text("Acme Labs", w)
    assert "2 active members" in text and "Most used: pinda" in text
    hook = "https://hooks.slack.com/services/T00000000/B00000000/" + "z" * 24
    enterprise.update_settings("ada", {"slackWebhook": hook, "weeklyDigest": True})
    mails = []
    with mock.patch.object(enterprise.requests, "post") as post, mock.patch("mailer.configured", return_value=True), \
         mock.patch("mailer.send_team_digest", side_effect=lambda *a: mails.append(a[0])):
        post.return_value.ok = True
        out = enterprise.run_weekly_digests()
    assert out == {"slack": 1, "email": 1} and mails == ["ada@acme.com"]
