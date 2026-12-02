"""The admin Users directory: everyone with an account, one row each, with search,
filters, sorting, paging, a summary and a CSV.

It joins Firestore (`users/{uid}`: plan, consent, onboarding) with Firebase Authentication
(sign-in methods, last sign-in, email verified, disabled), read in bulk so a page of
rows costs a couple of calls rather than one per person. The admin console caches it
for a minute.
"""
from __future__ import annotations

import csv
import io
import logging
from datetime import datetime, timedelta, timezone
from typing import Any

from firebase_admin import auth as fb_auth

import plans

log = logging.getLogger("userdir")

LIMIT = 5000
PAGE = 50
EDITIONS = ("students", "researchers", "enterprise")
SORTS = ("newest", "oldest", "seen", "name")
SEGMENTS = {
    "new7": "New this week",
    "active7": "Active this week",
    "dormant": "Not seen in 30 days",
    "unverified": "Email not verified",
    "optin": "Wants product updates",
    "noterms": "Hasn't accepted the terms yet",
    "notonboarded": "Didn't finish setup",
    "disabled": "Disabled",
    "paid": "Paying or gifted plan",
}


def _dt(v: Any) -> datetime | None:
    if not v:
        return None
    if isinstance(v, (int, float)):
        return datetime.fromtimestamp(v / 1000, timezone.utc)
    if hasattr(v, "timestamp"):
        return v if v.tzinfo else v.replace(tzinfo=timezone.utc)
    return None


def _iso(d: datetime | None) -> str | None:
    return d.isoformat() if d else None


def _row(uid: str, d: dict[str, Any], a: Any, org_names: dict[str, str]) -> dict[str, Any]:
    created = _dt(d.get("createdAt")) or (_dt(a.user_metadata.creation_timestamp) if a else None)
    seen = _dt(a.user_metadata.last_sign_in_timestamp) if a else None
    plan = plans.plan_of(d)
    return {
        "uid": uid,
        "displayName": d.get("displayName") or (a.display_name if a else "") or "",
        "email": d.get("email") or (a.email if a else "") or "",
        "edition": "enterprise" if d.get("orgId") else (d.get("edition") or "researchers"),
        "plan": plan, "planStatus": d.get("planStatus"),
        "org": org_names.get(d.get("orgId") or "", "") if d.get("orgId") else "", "orgRole": d.get("orgRole") or "",
        "verified": bool(a.email_verified) if a else bool(d.get("emailVerified")),
        "disabled": bool(a.disabled) if a else False,
        "providers": [p.provider_id for p in a.provider_data] if a else [],
        "updates": bool(d.get("emailUpdates")), "terms": bool(d.get("termsAcceptedAt")),
        "onboarded": bool(d.get("onboarded")), "role": d.get("role") or "",
        "interests": [str(x) for x in (d.get("interests") or [])][:6],
        "createdAt": _iso(created), "lastSeen": _iso(seen),
        "_c": created.timestamp() if created else 0.0, "_s": seen.timestamp() if seen else 0.0,
    }


def build(db) -> list[dict[str, Any]]:
    docs = {s.id: s.to_dict() or {} for s in db.collection("users").limit(LIMIT).stream()}
    auth: dict[str, Any] = {}
    try:
        for u in fb_auth.list_users().iterate_all():
            auth[u.uid] = u
            if len(auth) >= LIMIT:
                break
    except Exception:  # noqa: BLE001 - the list still works from Firestore alone
        log.warning("auth listing failed", exc_info=True)
    try:
        org_names = {o.id: (o.to_dict() or {}).get("name", "") for o in db.collection("orgs").limit(1000).stream()}
    except Exception:  # noqa: BLE001
        org_names = {}
    return [_row(uid, docs.get(uid) or {}, auth.get(uid), org_names) for uid in set(docs) | set(auth)]


def _now() -> float:
    return datetime.now(timezone.utc).timestamp()


def _in_segment(r: dict[str, Any], seg: str, now: float) -> bool:
    day = 86400
    return {
        "new7": lambda: r["_c"] and now - r["_c"] <= 7 * day,
        "active7": lambda: r["_s"] and now - r["_s"] <= 7 * day,
        "dormant": lambda: (not r["_s"] or now - r["_s"] > 30 * day) and (not r["_c"] or now - r["_c"] > 30 * day),
        "unverified": lambda: not r["verified"],
        "optin": lambda: r["updates"],
        "noterms": lambda: not r["terms"],
        "notonboarded": lambda: not r["onboarded"],
        "disabled": lambda: r["disabled"],
        "paid": lambda: r["plan"] in plans.PAID,
    }.get(seg, lambda: True)()


def select(rows: list[dict[str, Any]], q: str = "", edition: str = "", plan: str = "", segment: str = "",
           sort: str = "newest") -> list[dict[str, Any]]:
    now = _now()
    q = (q or "").strip().lower()
    out = []
    for r in rows:
        if q and q not in f"{r['displayName']} {r['email']} {r['uid']} {r['org']}".lower():
            continue
        if edition in EDITIONS and r["edition"] != edition:
            continue
        if plan == "paid" and r["plan"] not in plans.PAID:
            continue
        if plan and plan != "paid" and r["plan"] != plan:
            continue
        if segment and not _in_segment(r, segment, now):
            continue
        out.append(r)
    if sort == "oldest":
        out.sort(key=lambda r: r["_c"])
    elif sort == "seen":
        out.sort(key=lambda r: r["_s"], reverse=True)
    elif sort == "name":
        out.sort(key=lambda r: (r["displayName"] or r["email"] or r["uid"]).lower())
    else:
        out.sort(key=lambda r: r["_c"], reverse=True)
    return out


def public(r: dict[str, Any]) -> dict[str, Any]:
    return {k: v for k, v in r.items() if not k.startswith("_")}


def page(rows: list[dict[str, Any]], offset: int = 0, limit: int = PAGE) -> dict[str, Any]:
    limit = min(max(limit, 1), 200)
    offset = max(offset, 0)
    return {"users": [public(r) for r in rows[offset:offset + limit]], "matched": len(rows), "offset": offset, "limit": limit}


def summary(rows: list[dict[str, Any]]) -> dict[str, Any]:
    now = _now()
    n = len(rows)
    count = lambda seg: sum(1 for r in rows if _in_segment(r, seg, now))  # noqa: E731
    editions: dict[str, int] = {}
    plan_counts: dict[str, int] = {}
    providers: dict[str, int] = {}
    for r in rows:
        editions[r["edition"]] = editions.get(r["edition"], 0) + 1
        plan_counts[r["plan"]] = plan_counts.get(r["plan"], 0) + 1
        for p in set(r["providers"]):
            providers[p] = providers.get(p, 0) + 1
    return {
        "total": n, "new7": count("new7"), "active7": count("active7"), "dormant": count("dormant"),
        "verified": sum(1 for r in rows if r["verified"]), "optin": count("optin"), "paid": count("paid"),
        "disabled": count("disabled"), "notOnboarded": count("notonboarded"), "noTerms": count("noterms"),
        "editions": editions, "plans": plan_counts, "providers": providers,
    }


def to_csv(rows: list[dict[str, Any]]) -> str:
    out = io.StringIO()
    w = csv.writer(out)
    w.writerow(["name", "email", "edition", "plan", "organisation", "email verified", "wants updates", "accepted terms",
                "finished setup", "sign-in", "joined", "last seen", "user id"])
    yn = lambda b: "yes" if b else "no"  # noqa: E731
    for r in rows:
        cells = [r["displayName"], r["email"], r["edition"], r["plan"], r["org"], yn(r["verified"]), yn(r["updates"]), yn(r["terms"]),
                 yn(r["onboarded"]), " ".join(r["providers"]), r["createdAt"] or "", r["lastSeen"] or "", r["uid"]]
        # A spreadsheet runs anything that starts with = + - @ as a formula.
        w.writerow([("'" + c) if isinstance(c, str) and c[:1] in "=+-@" else c for c in cells])
    return out.getvalue()
