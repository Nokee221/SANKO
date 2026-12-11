import uuid, json, time, random, threading
from concurrent.futures import ThreadPoolExecutor
from collections import Counter
from s_setup import fresh
from h import *
srv, c = fresh("s3")
print("== Scenario 3: 16 telefona istovremeno, kasa, 100 KOLA na stanju")
v, owner = venue(c, "Stres", "STRES1", work_mode="kasa")
kola = item(c, v, "KOLA", 350, 100, sort=1)
kafa = item(c, v, "KAFA", 250, 7000, kind="stock", portion=7)
for i in range(8): worker(srv, owner, v, f"K{i}", f"{1000+i}")
phones = [login(srv, "STRES1", f"{1000+(i%8)}") for i in range(16)]
sid = str(uuid.uuid4()); phones[0].rpc("start_shift", p_token=phones[0].token, p_shift_id=sid)
res = Counter(); errs = Counter(); lock = threading.Lock()
def work(p, n):
    for _ in range(n):
        oid = str(uuid.uuid4())
        body = {"id": oid, "lines": [{"item_id": str(kola), "variant": "", "qty": random.choice([1,1,1,2,3])},
                                     {"item_id": str(kafa), "variant": random.choice(["", "Duža"]), "qty": random.randint(1,3)}]}
        for attempt in range(random.choice([1, 1, 2])):  # ponekad isto slanje dvaput (izgubljen odgovor)
            e = p.err("place_order", p_token=p.token, p_order=body)
            with lock:
                if e is None: res["ok"] += 1
                else: errs[e[0]] += 1
t = time.time()
with ThreadPoolExecutor(16) as ex:
    list(ex.map(lambda p: work(p, 40), phones))
dt = time.time() - t
print(f"  {sum(res.values())+sum(errs.values())} poziva za {dt:.1f} s; uspjelo {res['ok']}, greške {dict(errs)}")
check(set(errs) <= {"SK020"}, f"jedine greške su „nema dovoljno” (SK020), bez deadlocka i duplikata: {dict(errs)}")
kq = sql(c, "select coalesce(sum(ol.qty),0) from order_lines ol join orders o on o.id=ol.order_id where ol.item_id=%s", kola)[0][0]
fq = sql(c, "select coalesce(sum(ol.qty),0) from order_lines ol join orders o on o.id=ol.order_id where ol.item_id=%s", kafa)[0][0]
check(kq <= 100, f"KOLA nije prodana preko stanja: {kq} ≤ 100")
check(fq <= 1000, f"KAFA nije prodana preko stanja: {fq} porcija ≤ 1000")
nums = [r[0] for r in sql(c, "select number from orders where venue_id=%s order by number", v)]
check(nums == list(range(1, len(nums)+1)), f"brojevi narudžbi 1..{len(nums)} bez rupa i ponavljanja")
dup = sql(c, "select count(*) from (select order_id, item_id, variant from order_lines group by 1,2,3 having count(*)>1) x")[0][0]
check(dup == 0, "nema dupliranih stavki")
# Ponovljeno slanje ne smije duplirati količine:
bad = sql(c, "select count(*) from order_lines where qty > 3")[0][0]
check(bad == 0, f"ponovljeno slanje nije zbrojilo količine dvaput ({bad} stavki > 3)")
print(f"\nREZULTAT: {len(OKS)} ok, {len(FAILS)} pada")
for f in FAILS: print("  PADA:", f)
import sys
sys.exit(1 if FAILS else 0)
