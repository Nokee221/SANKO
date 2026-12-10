import uuid, json
from s_setup import fresh
from h import *
srv, c = fresh("s7")
print("== Scenario 7: sigurnost između lokala")
va, oa_ = venue(c, "A", "LOKALA", work_mode="kasa", kitchen=True)
vb, ob_ = venue(c, "B", "LOKALB", kitchen=True)
ka = item(c, va, "KOLA", 350, 50); kb = item(c, vb, "KOLA B", 350, 50)
jb = item(c, vb, "JELO B", 1000, 0, kind="jelo")
mb = item(c, vb, "MESO B", 0, 100, kind="namirnica")
sql(c, "insert into recipe_lines (venue_id, dish_id, ingredient_id, qty) values (%s,%s,%s,1)", vb, jb, mb)
worker(srv, oa_, va, "A1", "1111"); worker(srv, ob_, vb, "B1", "2222"); worker(srv, ob_, vb, "BK", "3333", role="kuhar")
a = login(srv, "LOKALA", "1111"); b = login(srv, "LOKALB", "2222")
sa = str(uuid.uuid4()); a.rpc("start_shift", p_token=a.token, p_shift_id=sa)
sb = str(uuid.uuid4()); b.rpc("start_shift", p_token=b.token, p_shift_id=sb)
obo = order(b, [(kb, 1), (jb, 1)])
e = a.err("place_order", p_token=a.token, p_order={"id": str(uuid.uuid4()), "lines": [{"item_id": str(kb), "variant": "", "qty": 1}]})
check(e is not None, f"konobar A ne kuca artikal lokala B ({e and e[1]})")
e = a.err("place_order", p_token=a.token, p_order={"id": obo["id"], "lines": [{"item_id": str(ka), "variant": "", "qty": 1}]})
check(e is not None, f"konobar A ne vidi narudžbu B preko istog id-a ({e and e[1]})")
for fn in ["set_order_done", "set_kitchen_done"]:
    e = a.err(fn, p_token=a.token, p_order_id=obo["id"], p_done=True)
    check(e is not None, f"{fn}: A ne dira narudžbu B ({e and e[1]})")
e = a.err("cancel_order", p_token=a.token, p_order_id=obo["id"], p_reason="x")
check(e is not None, f"A ne stornira narudžbu B ({e and e[1]})")
e = a.err("set_sold_out", p_token=a.token, p_item_id=jb, p_sold_out=True)
check(e is not None, f"A ne označava „Nema danas” jelu lokala B ({e and e[1]})")
check(not any(o["id"] == obo["id"] for o in a.rpc("kitchen_orders", p_token=a.token)), "kuhinja A ne vidi narudžbe B")
e = a.err("sync_shift", p_token=a.token, p_shift={"id": sb, "closed_at": None, "receipts": [], "expenses": [], "counts": []})
check(e is not None, f"A ne šalje smjenu lokala B ({e and e[1]})")
e = a.err("waiter_menu", p_token="pogresan-token")
check(e is not None, f"pogrešan token odbijen ({e and e[1]})")
owA = Api(srv, oa_)
for fn, kw in [("admin_current_stock", {"p_venue_id": vb}), ("admin_close_shift", {"p_shift_id": sb, "p_counts": [], "p_handover": {}}),
               ("admin_save_worker", {"p_venue_id": vb, "p_name": "X", "p_pin": "9999", "p_worker_id": None, "p_role": "konobar"}),
               ("vendor_set_kitchen_mode", {"p_venue_id": vb, "p_on": False}), ("vendor_overview", {})]:
    e = owA.err(fn, **kw); check(e is not None, f"gazda A: {fn} na B odbijen ({e and e[1][:60]})")
with owA.c.cursor() as cur:
    owA._role(cur)
    for t in ["orders", "order_lines", "items", "recipe_lines", "shifts", "workers"]:
        cur.execute(f"select count(*) from public.{t} where venue_id = %s" if t != "order_lines" else
                    "select count(*) from public.order_lines ol join public.orders o on o.id = ol.order_id where o.venue_id = %s", (vb,))
        n = cur.fetchone()[0]; check(n == 0, f"gazda A ne čita {t} lokala B ({n})")
    try:
        cur.execute("insert into public.recipe_lines (venue_id, dish_id, ingredient_id, qty) values (%s,%s,%s,5)", (vb, jb, mb)); check(False, "gazda A ne piše normativ lokala B")
    except Exception as ex: check(True, f"gazda A ne piše normativ lokala B ({type(ex).__name__})")
    cur.execute("reset role")
an = Api(srv)
with an.c.cursor() as cur:
    cur.execute("set role anon")
    for t in ["orders", "items", "recipe_lines", "workers"]:
        try: cur.execute(f"select count(*) from public.{t}"); n = cur.fetchone()[0]; check(n == 0, f"anon ne čita {t} ({n} redova)")
        except Exception as ex: check(True, f"anon ne čita {t} ({type(ex).__name__})")
    cur.execute("reset role")
dev = uuid.uuid4().hex
res = [an.rpc("waiter_login", p_venue_code="LOKALA", p_pin=f"{i:04d}", p_device_id=dev) for i in range(2000, 2006)]
check(res[-1]["code"] == "locked", f"posle 5 pogrešnih PIN-ova prijava zaključana ({res[-1].get('code')})")
r = an.rpc("waiter_login", p_venue_code="LOKALA", p_pin="1111", p_device_id=dev)
check(not r["ok"], "ni ispravan PIN ne prolazi dok je zaključano")
print(f"\nREZULTAT: {len(OKS)} ok, {len(FAILS)} pada")
for f in FAILS: print("  PADA:", f)
import sys
sys.exit(1 if FAILS else 0)
