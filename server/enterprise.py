"""Enterprise features that sit on top of orgs.py.

    settings        admin controls: Pinda on/off, allowed email domains, audit retention, Slack, billing details
    usage_report    who used what, per member, with a CSV
    invoice_pdf     a printable invoice for a month
    API keys        organisation keys for the public API (publicapi.py)
    export_user     everything we hold about one person, as JSON
    invites         invite teammates by email
    weekly digest   a Monday summary to Slack and, if turned on, to admins by email
"""
from __future__ import annotations

import csv
import hashlib
import io
import json
import logging
import re
import secrets
from datetime import datetime, timedelta, timezone
from typing import Any

import requests
from firebase_admin import firestore
from google.cloud.firestore_v1.field_path import FieldPath

import audit
import orgs
from orgs import OrgError
from security import get_firestore_client

log = logging.getLogger("enterprise")

SLACK_RE = re.compile(r"^https://hooks\.slack\.com/services/[A-Za-z0-9/_-]{20,200}$")
DOMAIN_RE = re.compile(r"^(?=.{4,100}$)[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$")
EMAIL_RE = re.compile(r"^[^@\s]{1,64}@[^@\s]{1,190}\.[^@\s]{2,}$")
RETENTION_CHOICES = (0, 30, 90, 180, 365)
MAX_KEYS = 10


def _db():
    return get_firestore_client()


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _who(profile: dict[str, Any]) -> str:
    return profile.get("displayName", "") or profile.get("email", "")


# ── Settings ─────────────────────────────────────────────────────────

def _clean_domains(v: Any) -> list[str]:
    items = re.split(r"[,\s;]+", v) if isinstance(v, str) else (v if isinstance(v, list) else [])
    out: list[str] = []
    for d in items:
        d = str(d).strip().lower().lstrip("@")
        if not d:
            continue
        if not DOMAIN_RE.match(d):
            raise OrgError(f"'{d}' isn't a valid email domain. Use something like company.com.")
        if d not in out:
            out.append(d)
    if len(out) > 10:
        raise OrgError("Up to 10 domains.")
    return out


def update_settings(uid: str, body: dict[str, Any]) -> dict[str, Any]:
    org_id, profile = orgs._require_org(uid, admin=True)
    upd: dict[str, Any] = {}
    changed: list[str] = []
    if "aiEnabled" in body:
        upd["settings.aiEnabled"] = bool(body["aiEnabled"])
        changed.append("pinda " + ("on" if body["aiEnabled"] else "off"))
    if "domainAllowlist" in body:
        upd["settings.domainAllowlist"] = _clean_domains(body["domainAllowlist"])
        changed.append("allowed domains")
    if "retentionDays" in body:
        try:
            days = int(body["retentionDays"])
        except (TypeError, ValueError):
            raise OrgError("Pick one of the retention choices.") from None
        if days not in RETENTION_CHOICES:
            raise OrgError("Pick one of the retention choices.")
        upd["settings.retentionDays"] = days
        changed.append("audit retention")
    if "weeklyDigest" in body:
        upd["settings.weeklyDigest"] = bool(body["weeklyDigest"])
        changed.append("weekly summary")
    if "slackWebhook" in body:
        hook = str(body["slackWebhook"] or "").strip()
        if hook and not SLACK_RE.match(hook):
            raise OrgError("That doesn't look like a Slack incoming webhook (it starts with https://hooks.slack.com/services/).")
        upd["settings.slackWebhook"] = hook or firestore.DELETE_FIELD
        changed.append("Slack " + ("connected" if hook else "disconnected"))
    if "billing" in body:
        b = body["billing"] if isinstance(body["billing"], dict) else {}
        clean = {k: str(b.get(k, "")).replace("\x00", "").strip()[:200] for k in ("companyName", "taxId", "address", "billingEmail")}
        if clean["billingEmail"] and not EMAIL_RE.match(clean["billingEmail"]):
            raise OrgError("The billing email doesn't look right.")
        upd["settings.billing"] = clean
        changed.append("billing details")
    if not upd:
        raise OrgError("Nothing to change.")
    _db().document(f"orgs/{org_id}").update(upd)
    orgs.forget_settings(org_id)
    audit.record(org_id, uid, "settings.updated", ", ".join(changed), actor_name=_who(profile))
    days = orgs.org_settings(org_id, fresh=True).get("retentionDays") or 0
    if "retentionDays" in body and days:
        audit.purge(org_id, days)
    return orgs.get_org(uid)


def slack(org_id: str, text: str) -> bool:
    """Posts a line to the organisation's Slack. The webhook must be a hooks.slack.com address."""
    hook = orgs.org_settings(org_id).get("slackWebhook") or ""
    if not SLACK_RE.match(hook):
        return False
    try:
        r = requests.post(hook, json={"text": text[:2900]}, timeout=5)
        return r.ok
    except requests.RequestException:
        return False


def slack_test(uid: str) -> bool:
    org_id, profile = orgs._require_org(uid, admin=True)
    if not orgs.org_settings(org_id, fresh=True).get("slackWebhook"):
        raise OrgError("Connect Slack first.")
    ok = slack(org_id, f"DSCVR is connected to this channel. {_who(profile) or 'An admin'} sent this test.")
    if not ok:
        raise OrgError("Slack didn't accept that message. Check the webhook address.", 502)
    return True


# ── Audit access ─────────────────────────────────────────────────────

def audit_log(uid: str, limit: int = 100, action: str = "") -> list[dict[str, Any]]:
    org_id, _ = orgs._require_org(uid, admin=True)
    days = orgs.org_settings(org_id).get("retentionDays") or 0
    if days:
        audit.purge(org_id, days)
    return audit.recent(org_id, limit, action if action in audit.ACTIONS else "")


def audit_csv(uid: str) -> str:
    org_id, profile = orgs._require_org(uid, admin=True)
    rows = audit.recent(org_id, 1000)
    audit.record(org_id, uid, "export.audit", actor_name=_who(profile))
    return audit.to_csv(rows)


# ── Usage report ─────────────────────────────────────────────────────

def usage_report(uid: str, month: str = "") -> dict[str, Any]:
    org_id, _ = orgs._require_org(uid, admin=True)
    month = month if re.fullmatch(r"\d{4}-\d{2}", month or "") else orgs._month()
    days, daily = orgs.month_usage(org_id, month)
    seat_days: dict[str, int] = {}
    per: dict[str, dict[str, int]] = {}
    features: dict[str, int] = {}
    api_requests = 0
    for d in days:
        for u, on in (d.get("seats") or {}).items():
            if on:
                seat_days[u] = seat_days.get(u, 0) + 1
        for u, v in (d.get("byUser") or {}).items():
            p = per.setdefault(u, {"requests": 0, "inputTokens": 0, "outputTokens": 0})
            for k in p:
                p[k] += int((v or {}).get(k) or 0)
        for f, n in (d.get("byFeature") or {}).items():
            features[f] = features.get(f, 0) + int(n or 0)
        api_requests += int(d.get("apiRequests") or 0)
    roster = {m.id: (m.to_dict() or {}) for m in _db().collection(f"orgs/{org_id}/members").get()}
    members = []
    for u in sorted(set(seat_days) | set(per) | set(roster)):
        p = per.get(u, {"requests": 0, "inputTokens": 0, "outputTokens": 0})
        info = roster.get(u) or {}
        ai = p["inputTokens"] / 1e6 * orgs.AI_INPUT_PER_M_USD + p["outputTokens"] / 1e6 * orgs.AI_OUTPUT_PER_M_USD
        members.append({"uid": u, "name": info.get("name") or ("Former member" if u not in roster else ""),
                        "email": info.get("email", ""), "role": info.get("role", ""),
                        "seatDays": seat_days.get(u, 0),
                        "seatCostUsd": round(min(seat_days.get(u, 0) * orgs.SEAT_DAY_USD, orgs.SEAT_MONTH_CAP_USD), 2),
                        "requests": p["requests"], "inputTokens": p["inputTokens"], "outputTokens": p["outputTokens"],
                        "aiCostUsd": round(ai, 2)})
    members.sort(key=lambda m: (-m["requests"], -m["seatDays"], m["name"]))
    return {"month": month, "totals": orgs.bill_for(days), "members": members, "daily": daily,
            "byFeature": dict(sorted(features.items(), key=lambda kv: -kv[1])), "apiRequests": api_requests}


def usage_csv(uid: str, month: str = "") -> str:
    rep = usage_report(uid, month)
    org_id, profile = orgs._require_org(uid, admin=True)
    out = io.StringIO()
    w = csv.writer(out)
    w.writerow(["name", "email", "role", "active days", "seat cost (USD)", "Pinda requests", "input tokens", "output tokens", "AI cost (USD)"])
    for m in rep["members"]:
        cells = [m["name"], m["email"], m["role"], m["seatDays"], m["seatCostUsd"], m["requests"], m["inputTokens"], m["outputTokens"], m["aiCostUsd"]]
        w.writerow([("'" + c) if isinstance(c, str) and c[:1] in "=+-@" else c for c in cells])
    audit.record(org_id, uid, "export.usage", rep["month"], actor_name=_who(profile))
    return out.getvalue()


# ── Invoice PDF ──────────────────────────────────────────────────────

def invoice_pdf(uid: str, month: str) -> tuple[bytes, str]:
    org_id, _ = orgs._require_org(uid, admin=True)
    if not re.fullmatch(r"\d{4}-\d{2}", month or ""):
        raise OrgError("Pick a month like 2026-11.")
    db = _db()
    org = db.document(f"orgs/{org_id}").get().to_dict() or {}
    paid = db.document(f"orgs/{org_id}/invoices/{month}").get().to_dict() or {}
    days, _ = orgs.month_usage(org_id, month)
    if not days:
        raise OrgError("There's no usage in that month.", 404)
    bill = orgs.bill_for(days)
    billing = (org.get("settings") or {}).get("billing") or {}
    number = f"DSCVR-{month.replace('-', '')}-{org_id[:6].upper()}"
    status = paid.get("status") or ("open" if month == orgs._month() else "due")
    return _render_invoice(number, month, org.get("name", ""), billing, bill, status, paid.get("paidAt")), number


def _render_invoice(number: str, month: str, org_name: str, billing: dict[str, str], bill: dict[str, Any],
                    status: str, paid_at: Any) -> bytes:
    from reportlab.lib import colors
    from reportlab.lib.pagesizes import A4
    from reportlab.lib.styles import ParagraphStyle, getSampleStyleSheet
    from reportlab.lib.units import mm
    from reportlab.platypus import Paragraph, SimpleDocTemplate, Spacer, Table, TableStyle

    ss = getSampleStyleSheet()
    body = ParagraphStyle("b", parent=ss["Normal"], fontName="Helvetica", fontSize=9.5, leading=13)
    muted = ParagraphStyle("m", parent=body, textColor=colors.HexColor("#666666"))
    h1 = ParagraphStyle("h1", parent=body, fontName="Helvetica-Bold", fontSize=20, leading=24)
    buf = io.BytesIO()
    doc = SimpleDocTemplate(buf, pagesize=A4, leftMargin=20 * mm, rightMargin=20 * mm, topMargin=18 * mm, bottomMargin=18 * mm,
                            title=f"Invoice {number}", author="AskPinda")
    esc = lambda s: (s or "").replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")  # noqa: E731
    first = datetime.strptime(month + "-01", "%Y-%m-%d")
    last = (first.replace(day=28) + timedelta(days=4)).replace(day=1) - timedelta(days=1)
    issued = (last + timedelta(days=1)).strftime("%d %b %Y")
    billed_to = [esc(billing.get("companyName") or org_name)]
    for k in ("address", "taxId", "billingEmail"):
        if billing.get(k):
            billed_to.append(esc(("Tax ID: " if k == "taxId" else "") + billing[k]))
    badge = {"paid": "PAID", "open": "IN PROGRESS", "due": "DUE"}.get(status, status.upper())
    story: list[Any] = [
        Paragraph("Invoice", h1), Spacer(1, 3),
        Paragraph(f"{esc(number)} · {badge}", muted), Spacer(1, 14),
        Table([[Paragraph("<b>From</b><br/>AskPinda<br/>Enugu, Nigeria<br/>mail@askpinda.com<br/>askpinda.com", body),
                Paragraph("<b>Billed to</b><br/>" + "<br/>".join(billed_to), body),
                Paragraph(f"<b>Period</b><br/>{first.strftime('%d %b')} to {last.strftime('%d %b %Y')}<br/><b>Issued</b><br/>{issued}", body)]],
              colWidths=[58 * mm, 62 * mm, 50 * mm], style=[("VALIGN", (0, 0), (-1, -1), "TOP")]),
        Spacer(1, 18),
    ]
    rows = [["Item", "Quantity", "Rate", "Amount"],
            ["DSCVR seats (billed per active day, capped per member)", f"{bill['seatDays']} days · {bill['activeMembers']} members",
             f"${orgs.SEAT_DAY_USD:.2f} per day, max ${orgs.SEAT_MONTH_CAP_USD:.2f}", f"${bill['seatCostUsd']:.2f}"],
            ["Pinda AI: input", f"{bill['inputTokens'] / 1e6:.3f} M tokens", f"${orgs.AI_INPUT_PER_M_USD:.2f} per M",
             f"${bill['inputTokens'] / 1e6 * orgs.AI_INPUT_PER_M_USD:.2f}"],
            ["Pinda AI: output", f"{bill['outputTokens'] / 1e6:.3f} M tokens", f"${orgs.AI_OUTPUT_PER_M_USD:.2f} per M",
             f"${bill['outputTokens'] / 1e6 * orgs.AI_OUTPUT_PER_M_USD:.2f}"],
            ["", "", "Total (USD)", f"${bill['totalUsd']:.2f}"]]
    rows = [[Paragraph(esc(str(c)), body) for c in r] for r in rows]
    t = Table(rows, colWidths=[72 * mm, 42 * mm, 36 * mm, 20 * mm])
    t.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#F1F2F6")), ("LINEBELOW", (0, 0), (-1, -2), 0.4, colors.HexColor("#DDDDE4")),
        ("LINEABOVE", (0, -1), (-1, -1), 0.8, colors.HexColor("#111111")), ("ALIGN", (3, 0), (3, -1), "RIGHT"),
        ("VALIGN", (0, 0), (-1, -1), "MIDDLE"), ("TOPPADDING", (0, 0), (-1, -1), 6), ("BOTTOMPADDING", (0, 0), (-1, -1), 6)]))
    story += [t, Spacer(1, 16)]
    if status == "paid" and hasattr(paid_at, "strftime"):
        story.append(Paragraph(f"Paid on {paid_at.strftime('%d %b %Y')}. Thank you.", body))
    elif status == "open":
        story.append(Paragraph("This month isn't over yet, so the amounts above can still grow. Final figures are fixed on the first day of next month.", muted))
    story += [Spacer(1, 10), Paragraph("Amounts are in US dollars and no tax is added. Usage is metered from your team's activity in DSCVR; "
                                       "the per-member breakdown is in Team, then Usage.", muted)]
    doc.build(story)
    return buf.getvalue()


# ── API keys ─────────────────────────────────────────────────────────

def _hash(raw: str) -> str:
    return hashlib.sha256(raw.encode()).hexdigest()


def create_api_key(uid: str, name: str) -> dict[str, Any]:
    org_id, profile = orgs._require_org(uid, admin=True)
    name = (name or "").replace("\x00", "").strip()[:60]
    if len(name) < 2:
        raise OrgError("Give the key a name so you can tell it apart later.")
    live = [k for k in list_api_keys(uid) if not k["revoked"]]
    if len(live) >= MAX_KEYS:
        raise OrgError(f"An organisation can have {MAX_KEYS} active keys. Revoke one first.")
    raw = "dsk_" + secrets.token_urlsafe(32)
    h = _hash(raw)
    _db().document(f"api_keys/{h}").set({"orgId": org_id, "name": name, "prefix": raw[:8], "createdBy": uid,
                                        "createdByName": _who(profile), "createdAt": _now()})
    audit.record(org_id, uid, "apikey.created", name, actor_name=_who(profile))
    return {"key": raw, "id": h[:16], "name": name, "prefix": raw[:8]}


def list_api_keys(uid: str) -> list[dict[str, Any]]:
    org_id, _ = orgs._require_org(uid, admin=True)
    out = []
    for d in _db().collection("api_keys").where("orgId", "==", org_id).get():
        x = d.to_dict() or {}
        iso = lambda v: v.isoformat() if hasattr(v, "isoformat") else None  # noqa: E731
        out.append({"id": d.id[:16], "name": x.get("name", ""), "prefix": x.get("prefix", ""), "createdBy": x.get("createdByName", ""),
                    "createdAt": iso(x.get("createdAt")), "lastUsedAt": iso(x.get("lastUsedAt")), "revoked": bool(x.get("revokedAt"))})
    out.sort(key=lambda k: k["createdAt"] or "", reverse=True)
    return out


def revoke_api_key(uid: str, key_id: str) -> None:
    org_id, profile = orgs._require_org(uid, admin=True)
    for d in _db().collection("api_keys").where("orgId", "==", org_id).get():
        if d.id[:16] == key_id:
            d.reference.update({"revokedAt": _now()})
            audit.record(org_id, uid, "apikey.revoked", (d.to_dict() or {}).get("name", ""), actor_name=_who(profile))
            return
    raise OrgError("No such key.", 404)


def lookup_api_key(raw: str) -> dict[str, Any] | None:
    """Returns the key's record (orgId, name) when it is live; None otherwise."""
    if not raw.startswith("dsk_") or len(raw) > 80:
        return None
    ref = _db().document(f"api_keys/{_hash(raw)}")
    d = ref.get().to_dict()
    if not d or d.get("revokedAt"):
        return None
    last = d.get("lastUsedAt")
    if not hasattr(last, "timestamp") or _now().timestamp() - last.timestamp() > 600:
        try:
            ref.update({"lastUsedAt": _now()})
        except Exception:  # noqa: BLE001
            pass
    return {"orgId": d["orgId"], "name": d.get("name", ""), "id": ref.id[:16]}


def count_api_request(org_id: str) -> None:
    try:
        _db().document(f"orgs/{org_id}/usage/{orgs._today()}").set(
            {"apiRequests": firestore.Increment(1), "updatedAt": _now()}, merge=True)
    except Exception:  # noqa: BLE001
        pass


# ── Download my data ─────────────────────────────────────────────────

_SECRET_KEY = re.compile(r"token|secret|password|authorization|webhook|subscriptioncode|customercode", re.I)


def _plain(v: Any) -> Any:
    if isinstance(v, dict):
        return {str(k): ("<removed>" if _SECRET_KEY.search(str(k)) else _plain(x)) for k, x in v.items()}
    if isinstance(v, (list, tuple, set)):
        return [_plain(x) for x in v]
    if hasattr(v, "isoformat"):
        return v.isoformat()
    if hasattr(v, "path") and hasattr(v, "id"):  # a Firestore document reference
        return v.path
    if hasattr(v, "latitude") and hasattr(v, "longitude"):
        return {"lat": v.latitude, "lng": v.longitude}
    if isinstance(v, (bytes, bytearray)):
        return f"<{len(v)} bytes>"
    if v is None or isinstance(v, (str, int, float, bool)):
        return v
    return str(v)


def _walk(ref, budget: list[int], depth: int = 0) -> dict[str, Any]:
    out: dict[str, Any] = {}
    if depth > 4:
        return out
    for col in ref.collections():
        docs = []
        for d in col.limit(5000).stream():
            if budget[0] <= 0:
                out["_truncated"] = True
                break
            budget[0] -= 1
            entry = {"id": d.id, "data": _plain(d.to_dict() or {})}
            sub = _walk(d.reference, budget, depth + 1)
            if sub:
                entry["collections"] = sub
            docs.append(entry)
        out[col.id] = docs
    return out


def export_user(uid: str, bucket=None) -> dict[str, Any]:
    db = _db()
    profile = db.document(f"users/{uid}").get().to_dict() or {}
    budget = [20000]
    data: dict[str, Any] = {
        "format": "dscvr-export-v1",
        "exportedAt": _now().isoformat(),
        "about": ("Everything DSCVR holds about this account: your profile and settings, your library and notes, "
                  "chat and study history, and the links you've shared. Uploaded files are listed by name; "
                  "download the files themselves from your library. Payment details and sign-in tokens are left out."),
        "profile": _plain(profile),
        "collections": _walk(db.document(f"users/{uid}"), budget),
    }
    try:
        data["sharedLinks"] = [{"id": s.id, **_plain(s.to_dict() or {})} for s in db.collection("shares").where("ownerId", "==", uid).get()]
    except Exception:  # noqa: BLE001
        data["sharedLinks"] = []
    if bucket is not None:
        try:
            data["files"] = [{"name": b.name.split(f"users/{uid}/", 1)[-1], "bytes": b.size,
                              "updated": b.updated.isoformat() if b.updated else None} for b in bucket.list_blobs(prefix=f"users/{uid}/")][:5000]
        except Exception:  # noqa: BLE001
            data["files"] = []
    if budget[0] <= 0:
        data["note"] = "This export hit its size limit. Email mail@askpinda.com for a complete copy."
    return data


def export_json(uid: str, bucket=None) -> bytes:
    return json.dumps(export_user(uid, bucket), indent=2, ensure_ascii=False).encode()


# ── Invites ──────────────────────────────────────────────────────────

def invite_by_email(uid: str, emails: Any) -> dict[str, Any]:
    import mailer
    org_id, profile = orgs._require_org(uid, admin=True)
    items = re.split(r"[,\s;]+", emails) if isinstance(emails, str) else (emails if isinstance(emails, list) else [])
    clean: list[str] = []
    for e in items:
        e = str(e).strip().lower()
        if e and e not in clean:
            clean.append(e)
    if not clean:
        raise OrgError("Add at least one email address.")
    if len(clean) > 20:
        raise OrgError("Invite up to 20 people at a time.")
    if not mailer.configured():
        raise OrgError("Email isn't set up on the server yet.", 503)
    org = _db().document(f"orgs/{org_id}").get().to_dict() or {}
    allowed = [d.lower() for d in (orgs.org_settings(org_id).get("domainAllowlist") or [])]
    sent, skipped = [], []
    for e in clean:
        if not EMAIL_RE.match(e):
            skipped.append({"email": e, "why": "Not a valid address"})
        elif allowed and e.rsplit("@", 1)[-1] not in allowed:
            skipped.append({"email": e, "why": "Outside your allowed domains"})
        else:
            sent.append(e)
    for e in sent:
        try:
            mailer.send_invite(e, org.get("name", "a team"), _who(profile), org.get("inviteCode", ""))
            audit.record(org_id, uid, "member.invited", e, actor_name=_who(profile))
        except Exception:  # noqa: BLE001
            log.warning("invite email failed", exc_info=True)
            skipped.append({"email": e, "why": "Couldn't send"})
    done = [e for e in sent if not any(s["email"] == e for s in skipped)]
    return {"sent": done, "skipped": skipped}


# ── Weekly summary ───────────────────────────────────────────────────

def _week(org_id: str) -> dict[str, Any]:
    db = _db()
    since = (_now() - timedelta(days=7)).strftime("%Y-%m-%d")
    col = db.collection(f"orgs/{org_id}/usage")
    docs = col.where(FieldPath.document_id(), ">=", col.document(since)).get()
    active: set[str] = set()
    requests_ = tokens = 0
    feats: dict[str, int] = {}
    for d in docs:
        x = d.to_dict() or {}
        active |= {u for u, on in (x.get("seats") or {}).items() if on}
        requests_ += int(x.get("requests") or 0)
        tokens += int(x.get("inputTokens") or 0) + int(x.get("outputTokens") or 0)
        for f, n in (x.get("byFeature") or {}).items():
            feats[f] = feats.get(f, 0) + int(n or 0)
    cutoff = _now() - timedelta(days=7)
    joined = [(m.to_dict() or {}).get("name") or (m.to_dict() or {}).get("email", "")
              for m in db.collection(f"orgs/{org_id}/members").get()
              if hasattr((m.to_dict() or {}).get("joinedAt"), "timestamp") and (m.to_dict() or {})["joinedAt"] >= cutoff]
    return {"active": len(active), "requests": requests_, "tokens": tokens,
            "top": [f for f, _ in sorted(feats.items(), key=lambda kv: -kv[1])[:3]], "joined": joined}


def weekly_digest_text(name: str, w: dict[str, Any]) -> str:
    lines = [f"*{name} on DSCVR: last 7 days*",
             f"• {w['active']} active member{'s' if w['active'] != 1 else ''}",
             f"• {w['requests']} Pinda request{'s' if w['requests'] != 1 else ''} ({w['tokens'] / 1e6:.2f} M tokens)"]
    if w["top"]:
        lines.append("• Most used: " + ", ".join(w["top"]))
    if w["joined"]:
        lines.append("• New: " + ", ".join(w["joined"][:8]))
    return "\n".join(lines)


def run_weekly_digests() -> dict[str, int]:
    import mailer
    sent_slack = sent_mail = 0
    for o in _db().collection("orgs").limit(2000).get():
        st = (o.to_dict() or {}).get("settings") or {}
        if not (st.get("slackWebhook") or st.get("weeklyDigest")):
            continue
        name = (o.to_dict() or {}).get("name", "Your team")
        w = _week(o.id)
        if st.get("slackWebhook") and slack(o.id, weekly_digest_text(name, w)):
            sent_slack += 1
        if st.get("weeklyDigest") and mailer.configured():
            for m in _db().collection(f"orgs/{o.id}/members").where("role", "==", "admin").get():
                md = m.to_dict() or {}
                if md.get("email"):
                    try:
                        mailer.send_team_digest(md["email"], md.get("name"), name, w)
                        sent_mail += 1
                    except Exception:  # noqa: BLE001
                        log.warning("team digest failed", exc_info=True)
    return {"slack": sent_slack, "email": sent_mail}
