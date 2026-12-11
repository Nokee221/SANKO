import uuid, json
from s_setup import fresh
from h import *
srv, c = fresh("s1")
print("== Scenario 1: Mire (kasa, jedan konobar, bez kuhinje)")
v, owner = venue(c, "Mire", "MIRE01", work_mode="kasa")
kola = item(c, v, "KOLA", 350, 10, sort=1)
kafa = item(c, v, "KAFA", 250, 1000, kind="stock", sort=0, portion=7)
worker(srv, owner, v, "Amra", "1111")
a = login(srv, "MIRE01", "1111")
sid = str(uuid.uuid4())
e = a.err("place_order", p_token=a.token, p_order={"id": str(uuid.uuid4()), "lines": [{"item_id": str(kola), "variant": "", "qty": 1}]})
check(e and e[0] == "SK021", f"narudžba bez otvorene smjene odbijena SK021 ({e})")
sh = a.rpc("start_shift", p_token=a.token, p_shift_id=sid)
check(len(sh["shift_lines"]) == 2, "smjena otvorena sa 2 artikla")
o1 = order(a, [(kola, 3)])
check(o1["number"] == 1, "prva narudžba broj 1")
e = a.err("place_order", p_token=a.token, p_order={"id": str(uuid.uuid4()), "lines": [{"item_id": str(kola), "variant": "", "qty": 8}]})
check(e and e[0] == "SK020", f"8 KOLA kad ima 7 odbijeno SK020 ({e and e[1]})")
oid = str(uuid.uuid4())
o2 = order(a, [(kola, 7)], oid=oid)
o2b = order(a, [(kola, 7)], oid=oid)
check(o2["id"] == o2b["id"] and o2["number"] == o2b["number"], "isto slanje dvaput = jedna narudžba")
n = sql(c, "select sum(ol.qty) from order_lines ol join orders o on o.id=ol.order_id where o.venue_id=%s", v)[0][0]
check(n == 10, f"ukupno naručeno 10 KOLA (ima {n})")
e = a.err("place_order", p_token=a.token, p_order={"id": str(uuid.uuid4()), "lines": [{"item_id": str(kola), "variant": "", "qty": 1}]})
check(e and e[0] == "SK020", "11. KOLA odbijena")
r = a.err("cancel_order", p_token=a.token, p_order_id=o1["id"], p_reason="Gost odustao")
check(r is None, f"storno prve narudžbe ({r})")
o3 = order(a, [(kola, 2)])
check(o3["number"] == 3, f"poslije storna ima opet robe, broj 3 (dobio {o3['number']})")
# kafa porcija 7 g: 1000 g = 142 porcije
e = a.err("place_order", p_token=a.token, p_order={"id": str(uuid.uuid4()), "lines": [{"item_id": str(kafa), "variant": "", "qty": 143}]})
check(e and e[0] == "SK020", f"143 kafe kad ima 142 porcije odbijeno ({e and e[1]})")
order(a, [(kafa, 142)])
ordered = a.rpc("shift_ordered", p_token=a.token, p_shift_id=sid)
print("  shift_ordered:", ordered)
# zatvaranje: stanje kao na telefonu kasa verzije: kola 1 (10-7-2), kafa 1000-142*7=6
closed = "2030-01-01T00:00:00Z"
payload = {"id": sid, "closed_at": closed, "receipts": [], "expenses": [{"id": str(uuid.uuid4()), "description": "Led", "amount": 500, "created_at": "2026-12-10T10:00:00Z"}],
           "counts": [{"item_id": str(kola), "closing_qty": 1}, {"item_id": str(kafa), "closing_qty": 6}], "kitchen": 1500, "cash": 1000, "card": 0}
r = a.err("sync_shift", p_token=a.token, p_shift=payload)
check(r is None, f"zaključenje smjene ({r})")
s = sql(c, "select closed_at is not null, kitchen, cash from shifts where id=%s", sid)[0]
check(s[0] and s[1] == 1500, f"bez kuhinje se ručno upisana kuhinja čuva (kitchen={s[1]})")
r = a.err("sync_shift", p_token=a.token, p_shift=payload)
check(r is None, "ponovljeno slanje zaključene smjene ne javlja grešku")
e = a.err("place_order", p_token=a.token, p_order={"id": str(uuid.uuid4()), "lines": [{"item_id": str(kola), "variant": "", "qty": 1}]})
check(e and e[0] == "SK021", "poslije zaključenja narudžba odbijena SK021")
sid2 = str(uuid.uuid4())
sh2 = a.rpc("start_shift", p_token=a.token, p_shift_id=sid2)
op = {l["item_name"]: l["opening_qty"] for l in sh2["shift_lines"]}
check(op == {"KOLA": 1, "KAFA": 6}, f"nova smjena preuzima stanje {op}")
ow = Api(srv, owner)
summ = ow.rpc("admin_shift_summaries", p_venue_id=v, p_from="2026-12-01", p_to="2027-06-01")
print("  admin_shift_summaries:", json.dumps(summ)[:400])
print(f"\nREZULTAT: {len(OKS)} ok, {len(FAILS)} pada")
for f in FAILS: print("  PADA:", f)
import sys
sys.exit(1 if FAILS else 0)
