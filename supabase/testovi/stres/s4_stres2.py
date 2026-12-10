import uuid, json, time, random, threading
from concurrent.futures import ThreadPoolExecutor
from collections import Counter
from s_setup import fresh
from h import *
srv, c = fresh("s4")
v, owner = venue(c, "Stres2", "STRES2", work_mode="kasa")
kola = item(c, v, "KOLA", 350, 1000000, sort=1)
for i in range(8): worker(srv, owner, v, f"K{i}", f"{1000+i}")
phones = [login(srv, "STRES2", f"{1000+(i%8)}") for i in range(16)]
sid = str(uuid.uuid4()); phones[0].rpc("start_shift", p_token=phones[0].token, p_shift_id=sid)

print("== 4a: 16 telefona × 150 narudžbi, dovoljno robe")
errs = Counter(); lock = threading.Lock()
def work(p):
    for _ in range(150):
        e = p.err("place_order", p_token=p.token, p_order={"id": str(uuid.uuid4()), "lines": [{"item_id": str(kola), "variant": "", "qty": 1}]})
        if e:
            with lock: errs[e] += 1
t = time.time()
with ThreadPoolExecutor(16) as ex: list(ex.map(work, phones))
n = sql(c, "select count(*) from orders where venue_id=%s", v)[0][0]
print(f"  {n} narudžbi za {time.time()-t:.1f} s")
check(not errs and n == 2400, f"svih 2400 primljeno bez greške ({dict(errs)})")
nums = [r[0] for r in sql(c, "select number from orders where venue_id=%s order by number", v)]
check(nums == list(range(1, 2401)), "brojevi 1..2400 bez rupa i ponavljanja")

print("== 4b: isti id narudžbe sa dva telefona u istom trenutku (50 puta)")
errs2 = Counter(); same = 0
for k in range(50):
    oid = str(uuid.uuid4()); bar = threading.Barrier(2); out = [None, None]
    def send(i):
        bar.wait()
        out[i] = phones[i].err("place_order", p_token=phones[i].token, p_order={"id": oid, "lines": [{"item_id": str(kola), "variant": "", "qty": 2}]})
    th = [threading.Thread(target=send, args=(i,)) for i in (0, 1)]
    [x.start() for x in th]; [x.join() for x in th]
    for o in out:
        if o: errs2[o[0]] += 1
q = sql(c, "select count(*), max(qty) from order_lines where qty=2 or qty=4")[0]
check(q[1] == 2, f"nijedna stavka nije udvostručena (max qty {q[1]})")
# Poznato (README): drugi poziv dobija 23505 umjesto narudžbe; ispravka poslije v1.0.
check(set(errs2) <= {"23505"}, f"jedina greška je poznata 23505, bez deadlocka ({dict(errs2)})")
if errs2: print(f"  POZNATO drugi telefon dobija grešku 23505 umjesto narudžbe ({errs2['23505']}×)")

print("== 4c: gazda zaključuje smjenu dok 16 telefona šalje narudžbe")
stop = threading.Event(); after_close = Counter(); accepted_after = []
closed_at = [None]
def stream(p):
    while not stop.is_set():
        oid = str(uuid.uuid4())
        e = p.err("place_order", p_token=p.token, p_order={"id": oid, "lines": [{"item_id": str(kola), "variant": "", "qty": 1}]})
        with lock:
            after_close[e[0] if e else "ok"] += 1
with ThreadPoolExecutor(17) as ex:
    fs = [ex.submit(stream, p) for p in phones]
    time.sleep(0.5)
    ow = Api(srv, owner)
    left = sql(c, "select 1000000 - coalesce(sum(qty),0) from order_lines")[0][0]
    e = ow.err("admin_close_shift", p_shift_id=sid, p_counts=[{"item_id": str(kola), "closing_qty": 0}], p_handover={"cash": 0, "card": 0})
    closed_at[0] = sql(c, "select closed_at from shifts where id=%s", sid)[0][0]
    time.sleep(0.5); stop.set()
    [f.result() for f in fs]
check(e is None, f"zaključenje usred narudžbi prošlo ({e})")
print("  ishodi poziva:", dict(after_close))
check(set(after_close) <= {"ok", "SK021"}, "samo „primljeno” ili „smjena zaključena” (bez deadlocka 40P01)")
late = sql(c, "select count(*) from orders where venue_id=%s and created_at > %s", v, closed_at[0])[0][0]
check(late == 0, f"nijedna narudžba primljena poslije zaključenja ({late})")
print(f"\nREZULTAT: {len(OKS)} ok, {len(FAILS)} pada")
for f in FAILS: print("  PADA:", f)
import sys
sys.exit(1 if FAILS else 0)
