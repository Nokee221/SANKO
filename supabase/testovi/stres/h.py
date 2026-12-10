"""Pomoćne funkcije za scenarije: postavljanje lokala i pozivi kao aplikacija."""
import json, uuid, contextlib
import psycopg
from psycopg.types.json import Jsonb
import db

FAILS = []
OKS = []


def check(cond, msg):
    (OKS if cond else FAILS).append(msg)
    print(("  OK   " if cond else "  FAIL ") + msg)


class Api:
    """Jedna veza = jedan telefon/korisnik. Poziva RPC kao anon ili gazda."""

    def __init__(self, srv, owner=None):
        self.c = db.connect(srv)
        self.owner = owner

    def _role(self, cur):
        if self.owner:
            cur.execute("set role authenticated")
            cur.execute("select set_config('request.jwt.claim.sub', %s, false)", (str(self.owner),))
        else:
            cur.execute("set role anon")

    def rpc(self, fn, **kw):
        cols = ", ".join(f"{k} => %({k})s" for k in kw)
        args = {k: (Jsonb(v) if isinstance(v, dict) or (isinstance(v, list) and not (v and isinstance(v[0], uuid.UUID))) else v) for k, v in kw.items()}
        with self.c.cursor() as cur:
            self._role(cur)
            try:
                cur.execute(f"select public.{fn}({cols})", args)
                row = cur.fetchone()
                return row[0] if row else None
            finally:
                cur.execute("reset role")

    def err(self, fn, **kw):
        """Vrati (sqlstate, poruka) greške ili None ako je poziv prošao."""
        try:
            self.rpc(fn, **kw)
            return None
        except psycopg.Error as e:
            return (e.sqlstate, str(e).split("\n")[0])


def sql(conn, q, *a):
    with conn.cursor() as cur:
        cur.execute(q, a)
        try:
            return cur.fetchall()
        except psycopg.ProgrammingError:
            return None


def venue(conn, name, code, work_mode="obracun", kasa_mode=False, kitchen=False):
    owner = uuid.uuid4()
    sql(conn, "insert into auth.users (id, email) values (%s, %s)", owner, f"{code.lower()}@test.ba")
    org = sql(conn, "insert into public.organizations (name) values (%s) returning id", name)[0][0]
    sql(conn, "insert into public.org_admins (org_id, user_id) values (%s, %s)", org, owner)
    v = sql(conn, """insert into public.venues (org_id, name, code, paid_until, work_mode, kasa_mode, kitchen_mode)
                     values (%s,%s,%s,current_date + 30,%s,%s,%s) returning id""",
            org, name, code, work_mode, kasa_mode, kitchen)[0][0]
    return v, owner


def item(conn, v, name, price, qty, kind="counter", sort=0, **extra):
    cols = ["venue_id", "name", "price", "initial_qty", "kind", "sort_order"] + list(extra)
    vals = [v, name, price, qty, kind, sort] + list(extra.values())
    q = f"insert into public.items ({','.join(cols)}) values ({','.join(['%s']*len(vals))}) returning id"
    return sql(conn, q, *vals)[0][0]


def worker(srv, owner, v, name, pin, role="konobar"):
    a = Api(srv, owner)
    a.rpc("admin_save_worker", p_venue_id=v, p_name=name, p_pin=pin, p_worker_id=None, p_role=role)
    return sql(a.c, "select id from public.workers where venue_id=%s and name=%s", v, name)[0][0]


def login(srv, code, pin):
    a = Api(srv)
    r = a.rpc("waiter_login", p_venue_code=code, p_pin=pin, p_device_id=uuid.uuid4().hex)
    assert r["ok"], r
    a.token = r["token"]
    return a


def order(api, lines, oid=None, table=None, note=None):
    oid = oid or str(uuid.uuid4())
    return api.rpc("place_order", p_token=api.token, p_order={
        "id": oid, "table_id": table, "note": note,
        "lines": [{"item_id": str(i), "variant": var, "qty": q} for (i, q, var) in
                  [(l + ("",)) if len(l) == 2 else l for l in lines]]})
