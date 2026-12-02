from datetime import datetime, timedelta, timezone

import userdir


def _r(uid, **kw):
    now = datetime.now(timezone.utc)
    base = {"uid": uid, "displayName": uid.title(), "email": f"{uid}@x.com", "edition": "researchers", "plan": "free", "planStatus": None,
            "org": "", "orgRole": "", "verified": True, "disabled": False, "providers": ["google.com"], "updates": False, "terms": True,
            "onboarded": True, "role": "", "interests": [], "createdAt": None, "lastSeen": None,
            "_c": (now - timedelta(days=100)).timestamp(), "_s": (now - timedelta(days=60)).timestamp()}
    base.update(kw)
    return base


ROWS = [
    _r("ann", _c=datetime.now(timezone.utc).timestamp() - 86400, _s=datetime.now(timezone.utc).timestamp() - 3600, updates=True),
    _r("bob", plan="max", edition="students", verified=False),
    _r("cat", disabled=True, onboarded=False, terms=False, displayName="=cmd()"),
]


def test_search_and_filters():
    assert [r["uid"] for r in userdir.select(ROWS, q="BOB@")] == ["bob"]
    assert [r["uid"] for r in userdir.select(ROWS, plan="paid")] == ["bob"]
    assert [r["uid"] for r in userdir.select(ROWS, edition="students")] == ["bob"]
    assert [r["uid"] for r in userdir.select(ROWS, segment="new7")] == ["ann"]
    assert [r["uid"] for r in userdir.select(ROWS, segment="active7")] == ["ann"]
    assert [r["uid"] for r in userdir.select(ROWS, segment="unverified")] == ["bob"]
    assert [r["uid"] for r in userdir.select(ROWS, segment="disabled")] == ["cat"]
    assert [r["uid"] for r in userdir.select(ROWS, segment="noterms")] == ["cat"]
    assert [r["uid"] for r in userdir.select(ROWS, segment="dormant")] == ["bob", "cat"] or \
        sorted(r["uid"] for r in userdir.select(ROWS, segment="dormant")) == ["bob", "cat"]


def test_sort_and_page():
    assert userdir.select(ROWS, sort="newest")[0]["uid"] == "ann"
    assert userdir.select(ROWS, sort="seen")[0]["uid"] == "ann"
    assert [r["uid"] for r in userdir.select(ROWS, sort="name")] == ["cat", "ann", "bob"]
    p = userdir.page(ROWS, offset=1, limit=1)
    assert p["matched"] == 3 and len(p["users"]) == 1
    assert all(not k.startswith("_") for k in p["users"][0])


def test_summary_counts():
    s = userdir.summary(ROWS)
    assert s["total"] == 3 and s["new7"] == 1 and s["paid"] == 1 and s["disabled"] == 1 and s["optin"] == 1
    assert s["providers"]["google.com"] == 3


def test_csv_is_formula_safe():
    out = userdir.to_csv(ROWS)
    assert "'=cmd()" in out and ",=cmd()" not in out
    assert out.splitlines()[0].startswith("name,email")
