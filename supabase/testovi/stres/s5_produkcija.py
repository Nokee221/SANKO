import uuid, json, re
from pathlib import Path
import db
from h import *
IZD = db.ROOT / "izdanja"
srv = db.server("s5"); c = db.connect(srv); db.init(c)
base = db.migrations(upto="20261126000000")
for f in base: db.run_file(c, f)
print(f"== Scenario 5: produkcija danas ({len(base)} migracija, zadnja {base[-1].name})")
owner = uuid.uuid4()
sql(c, "insert into auth.users (id, email) values (%s, 'mire@test.ba')", owner)
org = sql(c, "insert into organizations (name) values ('Mire') returning id")[0][0]
sql(c, "insert into org_admins (org_id, user_id) values (%s,%s)", org, owner)
v = sql(c, "insert into venues (org_id, name, code, paid_until) values (%s,'Mire','MIRE01',current_date+30) returning id", org)[0][0]
kola = item(c, v, "KOLA", 350, 50, sort=1, cost=150)
kafa = item(c, v, "KAFA", 250, 1000, kind="stock", portion=7, cost=2500)
sok = item(c, v, "SOK", 300, 20, sort=2)
t1 = sql(c, "insert into venue_tables (venue_id, name) values (%s,'Sto 1') returning id", v)[0][0]
ow = Api(srv, owner)
ow.rpc("admin_save_worker", p_venue_id=v, p_name="Amra", p_pin="1111", p_worker_id=None, p_role="konobar")
ow.rpc("admin_save_worker", p_venue_id=v, p_name="Bakir", p_pin="2222", p_worker_id=None, p_role="sank")
a = login(srv, "MIRE01", "1111"); b = login(srv, "MIRE01", "2222")
# Stara smjena 1, zaključena (stari sync_shift)
s1 = str(uuid.uuid4()); a.rpc("start_shift", p_token=a.token, p_shift_id=s1)
old_orders = [order(a, [(kola, 2), (kafa, 3)], table=str(t1)) for _ in range(5)]
b.rpc("set_order_done", p_token=b.token, p_order_id=old_orders[0]["id"], p_done=True)
rid = str(uuid.uuid4())
a.rpc("sync_shift", p_token=a.token, p_shift={"id": s1, "closed_at": "2030-01-01T00:00:00Z",
  "receipts": [{"id": rid, "created_at": "2026-12-09T08:00:00Z", "closed_at": "2026-12-09T08:05:00Z", "lines": [{"item_id": str(sok), "qty": 12}]}],
  "expenses": [{"id": str(uuid.uuid4()), "description": "Led", "amount": 500, "created_at": "2026-12-09T09:00:00Z"}],
  "counts": [{"item_id": str(kola), "closing_qty": 40}, {"item_id": str(kafa), "closing_qty": 895}, {"item_id": str(sok), "closing_qty": 30}],
  "kitchen": 2000, "cash": 4000, "card": 500})
# Smjena 2 ostaje OTVORENA preko migracije (najgori slučaj)
s2 = str(uuid.uuid4()); a.rpc("start_shift", p_token=a.token, p_shift_id=s2)
order(a, [(kola, 1)]); open_order = order(a, [(sok, 2)])
before = {t: sql(c, f"select count(*) from public.{t}")[0][0] for t in ["shifts","shift_lines","orders","order_lines","receipts","receipt_lines","expenses","workers","items"]}
old_sum = ow.rpc("admin_shift_summaries", p_venue_id=v, p_from="2026-12-01", p_to="2027-06-01")
print("  podaci prije:", before)

# Kao na produkciji: dva zbirna fajla, svaki jednom transakcijom
for f in ["produkcija_2026-11-29.sql", "produkcija_kasa.sql"]:
    try:
        db.run_file(c, IZD / f); check(True, f"{f} prošao")
    except Exception as e:
        check(False, f"{f}: {e}")
check_sql = re.search(r"```sql\n(select '1 toceno_ml'.*?);\n```", (db.ROOT / "supabase" / "ZA_PRODUKCIJU.md").read_text(encoding="utf-8"), re.S).group(1)
rows = c.execute(check_sql).fetchall()
check(all(r[1] == "da" for r in rows), "provjera iz ZA_PRODUKCIJU.md: sve „da” " + str([r for r in rows if r[1] != "da"]))
after = {t: sql(c, f"select count(*) from public.{t}")[0][0] for t in before}
check(after == before, f"nijedan red nije izgubljen ni dodat {after if after != before else ''}")
vm = sql(c, "select work_mode, kasa_mode, kitchen_mode from venues where id=%s", v)[0]
check(vm == ("obracun", False, False), f"Mire poslije migracija: obračun, bez više konobara, bez kuhinje {vm}")
new_sum = ow.rpc("admin_shift_summaries", p_venue_id=v, p_from="2026-12-01", p_to="2027-06-01")
def strip(s): return [{k: x[k] for k in ("sank","kitchen","expenses","cash","card","purchase") if k in x} for x in s]
check(strip(old_sum) == strip(new_sum), f"obračun stare smjene isti prije i poslije {strip(old_sum)} → {strip(new_sum)}")

# Postupak tačka 5: Mire na kasa
sql(c, "update venues set work_mode='kasa', kasa_mode=false where id=%s", v)
# Stara aplikacija (isti RPC-ovi) nastavlja otvorenu smjenu
r = a.err("start_shift", p_token=a.token, p_shift_id=s2); check(r is None, f"otvorena smjena se nastavlja ({r})")
o = order(a, [(kola, 3)]); check(o["number"] == 8, f"brojevi narudžbi idu dalje po danu lokala: 5 + 2 + ova = 8 (dobio {o['number']})")
e = a.err("place_order", p_token=a.token, p_order={"id": str(uuid.uuid4()), "lines": [{"item_id": str(sok), "variant": "", "qty": 29}]})
check(e and e[0] == "SK020", f"kasa: server ne pušta više soka nego ima ({e and e[1]})")
bar = b.rpc("waiter_orders", p_token=b.token, p_mine=False)
# Šank čuva nezavršene narudžbe 24 sata: 4 iz stare smjene + 3 iz ove.
check(len(bar) == 7, f"šank vidi 7 nezavršenih narudžbi ({len(bar)})")
b.rpc("set_order_done", p_token=b.token, p_order_id=open_order["id"], p_done=True)
mine = a.rpc("waiter_orders", p_token=a.token, p_mine=True)
check(any(m["id"] == open_order["id"] and m.get("done_at") for m in mine), "konobar vidi da je narudžba gotova")
r = a.err("sync_shift", p_token=a.token, p_shift={"id": s2, "closed_at": "2030-01-01T00:00:00Z", "receipts": [], "expenses": [],
  "counts": [{"item_id": str(kola), "closing_qty": 36}, {"item_id": str(kafa), "closing_qty": 895}, {"item_id": str(sok), "closing_qty": 28}],
  "kitchen": 0, "cash": 1650, "card": 0})
check(r is None, f"stara aplikacija zaključuje smjenu poslije migracija ({r})")
s3 = str(uuid.uuid4()); sh = a.rpc("start_shift", p_token=a.token, p_shift_id=s3)
op = {l["item_name"]: l["opening_qty"] for l in sh["shift_lines"]}
check(op == {"KOLA": 36, "KAFA": 895, "SOK": 28}, f"nova smjena preuzima stanje {op}")
st = ow.rpc("admin_stat_lines", p_venue_id=v, p_from="2026-12-01", p_to="2027-06-01")
check(st is not None, "izvještaj gazde radi preko starih i novih smjena")

# „Može ponovo: da” — drugo pokretanje
again = ["20261129010000_nabavna_stare_smjene.sql","20261130000000_prodano_iz_narudzbi.sql","20261130010000_dodaj_na_stanje.sql",
 "20261203010000_prodaja_konobara_svi_lokali.sql",
 "20261208000000_ispravke_izvjestaja.sql","20261208010000_ispravke_izvjestaja_2.sql","20261208020000_ispravke_izvjestaja_3.sql",
 "20261209000000_kuhinja.sql","20261210000000_kuhar.sql"]
snap = sql(c, "select count(*), sum(closing_qty) from shift_lines")[0]
for f in again:
    try: db.run_file(c, db.MIG / f); check(True, f"ponovo: {f}")
    except Exception as e: check(False, f"ponovo: {f}: {str(e)[:200]}")
vm = sql(c, "select work_mode, kasa_mode from venues where id=%s", v)[0]
check(vm == ("kasa", False), f"ponovno pokretanje ne vraća Mire na zadano {vm}")
check(sql(c, "select count(*), sum(closing_qty) from shift_lines")[0] == snap, "ponovno pokretanje ne mijenja podatke smjena")
print(f"\nREZULTAT: {len(OKS)} ok, {len(FAILS)} pada")
for f in FAILS: print("  PADA:", f)
import sys
sys.exit(1 if FAILS else 0)
