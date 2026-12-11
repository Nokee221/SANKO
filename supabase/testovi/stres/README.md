# Stres test baze

Pokreće prave migracije i SQL funkcije na lokalnom Postgresu koji oponaša Supabase
(role `anon`/`authenticated`, `auth.uid()`, zamjene za `pgcrypto` i `pg_net`). DEV i
produkcija se ne diraju; probne baze idu u privremeni folder (`%TEMP%\sanko_stres`).

## Priprema (jednom)

```powershell
python -m venv $env:TEMP\sanko_stres_env
& $env:TEMP\sanko_stres_env\Scripts\python -m pip install pgserver "psycopg[binary]" tzdata
```

## Pokretanje

Prvo napravite zbirni fajl za produkciju (scenarij 5 ga pokreće tačno kako ide na produkciju):

```powershell
python tool/za_produkciju.py
& $env:TEMP\sanko_stres_env\Scripts\python supabase/testovi/stres/sve.py
```

Pojedinačni scenarij: `...\python supabase/testovi/stres/s5_produkcija.py`.

## Scenariji

| Skripta | Šta provjerava |
|---|---|
| `s1_mire.py` | Mire: kasa, jedan konobar, bez kuhinje. Stanje, storno, ponovljeno slanje, zaključenje, prenos stanja. |
| `s2_kuhinja.py` | Kuhinja i kuhar: rutiranje jela i pića, „Gotovo” po mjestu, „Nema danas”, iznos kuhinje i namirnice po normativu. |
| `s3_stres.py` | 16 telefona istovremeno sa malo robe: ništa se ne proda preko stanja, brojevi bez rupa. |
| `s4_stres2.py` | 2.400 narudžbi istovremeno; isti id sa dva telefona; gazda zaključuje smjenu usred narudžbi. |
| `s5_produkcija.py` | Baza kao produkcija danas, sa podacima i otvorenom smjenom, pa zbirni fajlovi iz `izdanja/`; provjera iz `ZA_PRODUKCIJU.md`; ponovno pokretanje migracija označenih „Može ponovo: da”. |
| `s6_vise.py` | Kasa + više konobara + kuhinja: šef, ulazak u smjenu, završetak konobara, zaključenje. |
| `s7_sigurnost.py` | Lokal A ne čita ni mijenja ništa u lokalu B; anon ne čita tabele; zaključavanje prijave posle 5 pogrešnih PIN-ova. |

## Poznato (nije greška u bazi)

- `s4_stres2.py`, dio 4b: kad dva telefona pošalju isti id narudžbe u istom trenutku, drugi
  dobije grešku baze 23505 umjesto narudžbe. Duple narudžbe nema; ispravka je planirana poslije
  v1.0. Skripta to ispisuje kao „POZNATO”, a pada samo ako se pojavi neka druga greška.
