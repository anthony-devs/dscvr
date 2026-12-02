"""The DSCVR public API, for organisations.

An organisation admin creates a key in Team, then:

    curl -H "Authorization: Bearer dsk_..." "https://api.askpinda.com/v1/search?q=normalization&source=learn"

    GET /v1/me                         which organisation and key this is
    GET /v1/search?q=&source=&limit=&offset=&oa=1
                                       the same search as the app: source is all | learn | history

Keys are read-only. Search costs nothing, is limited to 60 requests a minute per key, and
each call is counted in the organisation's usage page. A revoked key stops working at once.
"""
from __future__ import annotations

import re
from functools import wraps
from typing import Callable

from flask import Blueprint, g, jsonify, request

import enterprise
import sources
from security import check_rate, sanitize

bp = Blueprint("publicapi", __name__, url_prefix="/v1")


def key_required(f: Callable) -> Callable:
    @wraps(f)
    def wrapper(*args, **kwargs):
        m = re.match(r"^Bearer (dsk_[A-Za-z0-9_-]{20,80})$", request.headers.get("Authorization", ""))
        if not m:
            return jsonify(error="Send your key as 'Authorization: Bearer dsk_...'."), 401
        try:
            key = enterprise.lookup_api_key(m.group(1))
        except Exception:  # noqa: BLE001
            return jsonify(error="The API is unavailable right now."), 503
        if not key:
            return jsonify(error="That key isn't valid, or it was revoked."), 401
        if (err := check_rate(f"key:{key['id']}", "api_key")):
            return jsonify(error=err), 429
        g.api_key = key
        enterprise.count_api_request(key["orgId"])
        return f(*args, **kwargs)
    return wrapper


@bp.route("/me")
@key_required
def me():
    return jsonify(organisation=g.api_key["orgId"], key=g.api_key["name"], version=1)


@bp.route("/search")
@key_required
def search():
    q = sanitize(request.args.get("q", ""), 300)
    if not q:
        return jsonify(error="Provide q."), 400
    source = request.args.get("source", "all")
    if source not in ("all", "learn", "history"):
        return jsonify(error="source must be all, learn or history."), 400
    try:
        limit = min(max(int(request.args.get("limit", 20)), 1), 50)
        offset = min(max(int(request.args.get("offset", 0)), 0), sources.POOL_MAX)
    except ValueError:
        return jsonify(error="limit and offset must be numbers."), 400
    try:
        pool = sources.search_pool(source, q, "relevance", None, request.args.get("oa") == "1", None)
    except Exception:  # noqa: BLE001
        return jsonify(error="Search is unavailable right now. Try again shortly."), 502
    out = sources.page(pool["papers"], offset, limit)
    return jsonify(results=out["papers"], offset=out["offset"], total=out["total"], hasMore=out["hasMore"])
