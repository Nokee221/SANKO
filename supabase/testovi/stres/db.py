"""Lokalni Postgres koji oponaša Supabase, za stres test migracija i SQL funkcija."""
import os, re, sys, shutil, tempfile
from pathlib import Path
import pgserver, psycopg

ROOT = Path(__file__).resolve().parents[3]
MIG = ROOT / "supabase" / "migrations"
# Podaci probnih baza idu u privremeni folder, ne u repo.
DATA = Path(tempfile.gettempdir()) / "sanko_stres"


def _timezones():
    """pgserver dolazi bez baze vremenskih zona; uzima se iz paketa tzdata (isti format)."""
    import tzdata
    dst = Path(pgserver.__file__).parent / "pginstall" / "share" / "postgresql" / "timezone"
    if not (dst / "Europe" / "Sarajevo").exists():
        shutil.copytree(Path(tzdata.__file__).parent / "zoneinfo", dst, dirs_exist_ok=True)


_timezones()

STUBS = r"""
do $$ begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
  if not exists (select 1 from pg_roles where rolname='authenticator') then create role authenticator noinherit login; end if;
end $$;
grant anon, authenticated, service_role to authenticator;
grant usage on schema public to anon, authenticated, service_role;
create schema if not exists extensions;
grant usage on schema extensions to anon, authenticated, service_role;
create schema if not exists auth;
grant usage on schema auth to anon, authenticated, service_role;
create table if not exists auth.users (
  id uuid primary key default gen_random_uuid(),
  email text unique,
  encrypted_password text,
  raw_app_meta_data jsonb default '{}'::jsonb,
  raw_user_meta_data jsonb default '{}'::jsonb,
  created_at timestamptz default now(),
  updated_at timestamptz default now(),
  email_confirmed_at timestamptz,
  last_sign_in_at timestamptz,
  aud text, role text, instance_id uuid, is_anonymous boolean default false
);
create or replace function auth.uid() returns uuid language sql stable as $f$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$f$;
create or replace function auth.role() returns text language sql stable as $f$
  select nullif(current_setting('request.jwt.claim.role', true), '')
$f$;
create or replace function auth.jwt() returns jsonb language sql stable as $f$
  select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb
$f$;
grant execute on all functions in schema auth to anon, authenticated, service_role;
create schema if not exists net;
create or replace function net.http_post(url text, body jsonb default '{}'::jsonb,
  params jsonb default '{}'::jsonb, headers jsonb default '{}'::jsonb,
  timeout_milliseconds int default 1000) returns bigint language sql as $f$ select 1::bigint $f$;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
"""


def prep(sql: str) -> str:
    # pg_net nije dostupan lokalno; stub je net.http_post gore.
    sql = re.sub(r"create extension if not exists pg_net[^;]*;", "-- pg_net (stub)", sql)
    return re.sub(r"create extension if not exists pgcrypto[^;]*;", "-- pgcrypto (stub)", sql)


def server(name: str, fresh: bool = True):
    d = DATA / name
    if fresh and d.exists():
        shutil.rmtree(d, ignore_errors=True)
    d.mkdir(parents=True, exist_ok=True)
    srv = pgserver.get_server(str(d), cleanup_mode="stop")
    return srv


def connect(srv, autocommit=True):
    return psycopg.connect(srv.get_uri(), autocommit=autocommit)


def init(conn):
    conn.execute(STUBS)
    # pgcrypto nije u pgserver-u: dosljedna zamjena (crypt(x, hash) = hash ako se x poklapa).
    conn.execute("""
      create or replace function extensions.gen_salt(text) returns text language sql as
        $f$ select 'S$' $f$;
      create or replace function extensions.gen_salt(text, int) returns text language sql as
        $f$ select 'S$' $f$;
      create or replace function extensions.crypt(p text, s text) returns text language sql
        immutable as $f$ select 'S$' || md5(p) $f$;
      grant execute on all functions in schema extensions to anon, authenticated, service_role;
    """)


def run_file(conn, path: Path, label=None):
    sql = prep(path.read_text(encoding="utf-8"))
    try:
        with conn.transaction():
            conn.execute(sql)
    except Exception as e:
        raise RuntimeError(f"{label or path.name}: {e}") from e


def migrations(upto: str | None = None, after: str | None = None):
    files = sorted(MIG.glob("*.sql"))
    out = []
    for f in files:
        if after and f.name <= after:
            continue
        out.append(f)
        if upto and f.name.startswith(upto):
            break
    return out
