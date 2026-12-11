import uuid, json
from s_setup import fresh
from h import *
srv, c = fresh("s2")
print("== Scenario 2: kuhinja (obračun, kitchen_mode, kuhar)")
v, owner = venue(c, "Grill", "GRILL1", work_mode="obracun", kitchen=False)
meso = item(c, v, "MESO", 0, 5000, kind="namirnica", sort=10, cost=18)
lep = item(c, v, "LEPINJA", 0, 40, kind="namirnica", sort=11, cost=50)
cev = item(c, v, "ĆEVAPI 10", 1200, 0, kind="jelo", sort=5)
kola = item(c, v, "KOLA", 350, 100, sort=1)
sql(c, "insert into public.recipe_lines (venue_id, dish_id, ingredient_id, qty) values (%s,%s,%s,250),(%s,%s,%s,1)", v, cev, meso, v, cev, lep)
ow = Api(srv, owner)
e = ow.err("admin_save_worker", p_venue_id=v, p_name="Kemo", p_pin="3333", p_worker_id=None, p_role="kuhar")
check(e is not None, f"kuhar se ne može dodati dok kuhinja nije uključena ({e and e[1]})")
sql(c, "update venues set kitchen_mode=true where id=%s", v)
worker(srv, owner, v, "Amra", "1111")
worker(srv, owner, v, "Bakir", "2222", role="sank")
a = login(srv, "GRILL1", "1111"); b = login(srv, "GRILL1", "2222")
menu = a.rpc("waiter_menu", p_token=a.token)
names = {i["name"] for i in menu["items"]}
check("MESO" not in names and "ĆEVAPI 10" in names, f"meni: jela da, namirnice ne ({sorted(names)})")
sid = str(uuid.uuid4()); a.rpc("start_shift", p_token=a.token, p_shift_id=sid)
# bez kuhara: jelo ide na šank
o0 = order(a, [(cev, 1), (kola, 1)])
tk = sql(c, "select bool_or(to_kitchen) from order_lines where order_id=%s", o0["id"])[0][0]
check(tk is False, "bez kuhara jelo ide na šank")
r = b.err("set_order_done", p_token=b.token, p_order_id=o0["id"], p_done=True)
done = sql(c, "select done_at is not null from orders where id=%s", o0["id"])[0][0]
check(r is None and done, "bez kuhara šank sam završava narudžbu")
worker(srv, owner, v, "Kemo", "3333", role="kuhar")
k = login(srv, "GRILL1", "3333")
o1 = order(a, [(cev, 2), (kola, 1)], note="bez luka")
lines = dict(sql(c, "select item_name, to_kitchen from order_lines where order_id=%s", o1["id"]))
check(lines == {"ĆEVAPI 10": True, "KOLA": False}, f"sa kuharom: jelo u kuhinju, piće na šank {lines}")
bar = b.rpc("waiter_orders", p_token=b.token, p_mine=False)
bo = [o for o in bar if o["id"] == o1["id"]]
bl = bo and [l["name"] for l in bo[0]["lines"]]
check(bl == ["KOLA"], f"šank vidi samo piće ({bl})")
ko = k.rpc("kitchen_orders", p_token=k.token)
kk = [o for o in ko if o["id"] == o1["id"]]
check(kk and [l["name"] for l in kk[0]["lines"]] == ["ĆEVAPI 10"], "kuhinja vidi samo jelo")
o2 = order(a, [(cev, 1)])
bar = b.rpc("waiter_orders", p_token=b.token, p_mine=False)
check(all(o["id"] != o2["id"] for o in bar), "narudžba samo sa jelom ne ide na šank")
b.rpc("set_order_done", p_token=b.token, p_order_id=o1["id"], p_done=True)
st = sql(c, "select bar_done_at is not null, done_at is not null from orders where id=%s", o1["id"])[0]
check(st == (True, False), f"šank gotov, a narudžba čeka kuhinju {st}")
# Server ne provjerava ulogu (kao ni set_order_done); šta ko vidi određuje telefon.
k.rpc("set_kitchen_done", p_token=k.token, p_order_id=o1["id"], p_done=True)
st = sql(c, "select kitchen_done_at is not null, done_at is not null from orders where id=%s", o1["id"])[0]
check(st == (True, True), "kuhinja gotova → narudžba gotova")
# nema danas
k.rpc("set_sold_out", p_token=k.token, p_item_id=cev, p_sold_out=True)
so = a.rpc("sold_out_items", p_token=a.token)
check(str(cev) in json.dumps(so), f"konobar vidi „Nema danas” ({so})")
e = a.err("place_order", p_token=a.token, p_order={"id": str(uuid.uuid4()), "lines": [{"item_id": str(cev), "variant": "", "qty": 1}]})
print(f"  INFO server prima rasprodato jelo: {'da' if e is None else 'ne ' + str(e)}")
k.rpc("set_sold_out", p_token=k.token, p_item_id=cev, p_sold_out=False)
# storno jela ne ulazi u kuhinju ni namirnice
o3 = order(a, [(cev, 4)])
a.rpc("cancel_order", p_token=a.token, p_order_id=o3["id"], p_reason="Gost odustao")
# zatvaranje: jela kucana nestornirana: o0 1 (prije kuhara) + o1 2 + o2 1 (+ moguće rasprodato 1) 
dishes = sql(c, "select coalesce(sum(ol.qty),0) from order_lines ol join orders o on o.id=ol.order_id where o.cancelled_at is null and ol.item_id=%s", cev)[0][0]
payload = {"id": sid, "closed_at": "2030-01-01T00:00:00Z", "receipts": [], "expenses": [],
           "counts": [{"item_id": str(kola), "closing_qty": 96}, {"item_id": str(cev), "closing_qty": 0}], "kitchen": 0, "cash": 0, "card": 0}
r = a.err("sync_shift", p_token=a.token, p_shift=payload)
check(r is None, f"zaključenje bez stanja namirnica ({r})")
s = sql(c, "select kitchen from shifts where id=%s", sid)[0][0]
check(s == dishes * 1200, f"kuhinja iz kucanih jela: {s} = {dishes}×12,00 KM")
cl = dict(sql(c, "select item_name, closing_qty from shift_lines where shift_id=%s and kind='namirnica'", sid))
check(cl == {"MESO": 5000 - 250 * dishes, "LEPINJA": 40 - dishes}, f"namirnice po normativu {cl} (jela {dishes})")
summ = ow.rpc("admin_shift_summaries", p_venue_id=v, p_from="2026-12-01", p_to="2027-06-01")
print("  sažetak:", json.dumps(summ, ensure_ascii=False)[:300])
print(f"\nREZULTAT: {len(OKS)} ok, {len(FAILS)} pada")
for f in FAILS: print("  PADA:", f)
import sys
sys.exit(1 if FAILS else 0)
