"""Organisation audit log: who did what, and when.

  orgs/{orgId}/audit/{autoId}   ts, actor (uid), actorName, action, target, meta{}

Every admin-level change writes one line. Admins read it in the Team page and can
export it as CSV. Writing is best-effort (a failed write is logged, and never blocks
the action it describes). The retention setting trims old lines.
"""
from __future__ import annotations

import csv
import io
import logging
from datetime import datetime, timedelta, timezone
from typing import Any

from security import get_firestore_client

log = logging.getLogger("audit")

# Every action name the server writes, with a plain-English label for the log and the CSV.
ACTIONS = {
    "org.created": "Created the organisation",
    "member.joined": "Joined with the invite code",
    "member.invited": "Sent an invite email",
    "member.removed": "Removed a member",
    "member.left": "Left the organisation",
    "member.role": "Changed a member's role",
    "invite.rotated": "Reset the invite code",
    "settings.updated": "Changed organisation settings",
    "apikey.created": "Created an API key",
    "apikey.revoked": "Revoked an API key",
    "invoice.paid": "Paid an invoice",
    "export.usage": "Exported usage",
    "export.audit": "Exported this audit log",
}


def _now() -> datetime:
    return datetime.now(timezone.utc)


def record(org_id: str, actor_uid: str, action: str, target: str = "", meta: dict[str, Any] | None = None,
           actor_name: str = "") -> None:
    """Adds one line. Never raises."""
    try:
        get_firestore_client().collection(f"orgs/{org_id}/audit").add({
            "ts": _now(), "actor": actor_uid, "actorName": (actor_name or "")[:80],
            "action": action, "target": (target or "")[:160], "meta": meta or {},
        })
    except Exception:  # noqa: BLE001
        log.warning("audit write failed for %s", action, exc_info=True)


def _row(doc) -> dict[str, Any]:
    d = doc.to_dict() or {}
    ts = d.get("ts")
    return {"id": doc.id, "ts": ts.isoformat() if hasattr(ts, "isoformat") else None,
            "actor": d.get("actor", ""), "actorName": d.get("actorName", ""),
            "action": d.get("action", ""), "label": ACTIONS.get(d.get("action", ""), d.get("action", "")),
            "target": d.get("target", ""), "meta": d.get("meta") or {}}


def recent(org_id: str, limit: int = 100, action: str = "") -> list[dict[str, Any]]:
    limit = min(max(int(limit), 1), 1000)
    q = get_firestore_client().collection(f"orgs/{org_id}/audit")
    if action:
        q = q.where("action", "==", action)
    return [_row(d) for d in q.order_by("ts", direction="DESCENDING").limit(limit).get()]


def to_csv(rows: list[dict[str, Any]]) -> str:
    out = io.StringIO()
    w = csv.writer(out)
    w.writerow(["time (UTC)", "who", "what", "detail", "action code"])
    for r in rows:
        meta = "; ".join(f"{k}={v}" for k, v in (r.get("meta") or {}).items())
        detail = " ".join(x for x in (r.get("target", ""), meta) if x)
        # A spreadsheet runs anything that starts with = + - @ as a formula.
        cells = [r.get("ts") or "", r.get("actorName") or r.get("actor") or "", r.get("label", ""), detail, r.get("action", "")]
        w.writerow([("'" + c) if isinstance(c, str) and c[:1] in "=+-@" else c for c in cells])
    return out.getvalue()


def purge(org_id: str, days: int) -> int:
    """Deletes lines older than `days` (0 keeps everything). Returns how many went."""
    if not days or days <= 0:
        return 0
    cutoff = _now() - timedelta(days=days)
    db = get_firestore_client()
    n = 0
    while True:
        docs = db.collection(f"orgs/{org_id}/audit").where("ts", "<", cutoff).limit(400).get()
        if not docs:
            return n
        batch = db.batch()
        for d in docs:
            batch.delete(d.reference)
        batch.commit()
        n += len(docs)
