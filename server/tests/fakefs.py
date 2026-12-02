"""A small in-memory stand-in for Firestore, enough for the organisation tests."""
from __future__ import annotations

import copy
from typing import Any

from firebase_admin import firestore

DELETE = firestore.DELETE_FIELD


def _apply(dst: dict[str, Any], src: dict[str, Any]) -> None:
    for k, v in src.items():
        if v is DELETE:
            dst.pop(k, None)
        elif isinstance(v, firestore.Increment):
            dst[k] = dst.get(k, 0) + v.value
        elif isinstance(v, dict) and (not v or any(isinstance(x, (dict, firestore.Increment)) or x is DELETE for x in v.values())
                                       or isinstance(dst.get(k), dict)):
            dst.setdefault(k, {})
            if not isinstance(dst[k], dict):
                dst[k] = {}
            _apply(dst[k], v)
        else:
            dst[k] = copy.deepcopy(v)


def _dotted(dst: dict[str, Any], key: str, v: Any) -> None:
    parts = key.split(".")
    for p in parts[:-1]:
        dst = dst.setdefault(p, {})
    _apply(dst, {parts[-1]: v})


class Snap:
    def __init__(self, ref: "Ref", data: dict[str, Any] | None):
        self.reference, self.id, self._d = ref, ref.id, data

    @property
    def exists(self) -> bool:
        return self._d is not None

    def to_dict(self):
        return copy.deepcopy(self._d) if self._d is not None else None


class Ref:
    def __init__(self, db: "FakeDB", path: str):
        self.db, self.path = db, path
        self.id = path.rsplit("/", 1)[-1]

    @property
    def parent(self):
        return Col(self.db, self.path.rsplit("/", 1)[0])

    def get(self, **_):
        return Snap(self, copy.deepcopy(self.db.docs.get(self.path)))

    def set(self, data, merge=False):
        if merge and self.path in self.db.docs:
            _apply(self.db.docs[self.path], data)
        else:
            self.db.docs[self.path] = {}
            _apply(self.db.docs[self.path], data)

    def update(self, data):
        if self.path not in self.db.docs:
            raise KeyError(self.path)
        for k, v in data.items():
            _dotted(self.db.docs[self.path], k, v)

    def delete(self):
        self.db.docs.pop(self.path, None)

    def collection(self, name):
        return Col(self.db, f"{self.path}/{name}")

    def collections(self):
        names = {p[len(self.path) + 1:].split("/")[0] for p in self.db.docs if p.startswith(self.path + "/")}
        return [Col(self.db, f"{self.path}/{n}") for n in sorted(names)]


class Col:
    def __init__(self, db: "FakeDB", path: str, filters=None, order=None, lim=None):
        self.db, self.path, self.filters, self.order, self.lim = db, path, filters or [], order, lim
        self.id = path.rsplit("/", 1)[-1]

    def document(self, doc_id=None):
        self.db.n += 1
        return Ref(self.db, f"{self.path}/{doc_id or 'auto%d' % self.db.n}")

    def add(self, data):
        r = self.document()
        r.set(data)
        return None, r

    def where(self, field, op, value):
        return Col(self.db, self.path, self.filters + [(field, op, value)], self.order, self.lim)

    def order_by(self, field, direction="ASCENDING"):
        return Col(self.db, self.path, self.filters, (field, direction), self.lim)

    def limit(self, n):
        return Col(self.db, self.path, self.filters, self.order, n)

    def select(self, _):
        return self

    def _rows(self):
        prefix = self.path + "/"
        rows = [(p[len(prefix):], d) for p, d in self.db.docs.items() if p.startswith(prefix) and "/" not in p[len(prefix):]]
        for field, op, val in self.filters:
            if field == "__name__":
                assert not isinstance(val, str), "real Firestore needs a document reference here"
                val = val.path.rsplit("/", 1)[-1]
            def get(i, d):
                return i if field == "__name__" else d.get(field)
            ops = {"==": lambda a, b: a == b, "<": lambda a, b: a is not None and a < b, ">=": lambda a, b: a is not None and a >= b,
                   "<=": lambda a, b: a is not None and a <= b}
            rows = [(i, d) for i, d in rows if ops[op](get(i, d), val)]
        if self.order:
            rows.sort(key=lambda r: r[1].get(self.order[0]) or 0, reverse=self.order[1] == "DESCENDING")
        else:
            rows.sort(key=lambda r: r[0])
        return rows[: self.lim] if self.lim else rows

    def get(self):
        return [Snap(Ref(self.db, f"{self.path}/{i}"), copy.deepcopy(d)) for i, d in self._rows()]

    def stream(self):
        return iter(self.get())


class Batch:
    def __init__(self):
        self.ops = []

    def set(self, ref, data, merge=False):
        self.ops.append(lambda: ref.set(data, merge=merge))

    def update(self, ref, data):
        self.ops.append(lambda: ref.update(data))

    def delete(self, ref):
        self.ops.append(ref.delete)

    def commit(self):
        for op in self.ops:
            op()


class FakeDB:
    def __init__(self):
        self.docs: dict[str, dict[str, Any]] = {}
        self.n = 0

    def document(self, path):
        return Ref(self, path)

    def collection(self, path):
        return Col(self, path)

    def batch(self):
        return Batch()
