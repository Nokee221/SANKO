# Šta čeka za produkcijsku bazu

Sve što je urađeno i isprobano na DEV bazi (`jobfjsfmpjzrakkoptis`), a još nije pokrenuto na
produkcijskoj (`nqbxlcxybkydhiiqnuqf`). Dopunjava se pri svakoj novoj migraciji. Kad nešto ode na
produkciju, upišite datum u kolonu „Produkcija”.

Na produkciji radi lokal Mire sa Ademovom kasa aplikacijom (a963945). Sve ispod je pisano tako da ga ne
mijenja: migracije samo dodaju kolone i funkcije, a novi način rada (više konobara u smjeni,
provjera stanja na serveru) važi samo za lokal kojem ga superadmin uključi. Zadano je isključen.

## Redoslijed

| # | Fajl | Šta donosi | Može ponovo? | DEV | Produkcija |
|---|---|---|---|---|---|
| 1 | `migrations/20261129000000_toceno_ml.sql` | točeno piće u mililitrima | ne | da | ? (dato 29.11. kao `produkcija_2026-11-29.sql`) |
| 2 | `migrations/20261129010000_nabavna_stare_smjene.sql` | nabavna cijena i za ranije smjene | da | da | ? (isto) |
| 3 | `migrations/20261130000000_prodano_iz_narudzbi.sql` | prodano iz narudžbi (Ademova kasa grana) | da | da | ne |
| 4 | `migrations/20261130010000_dodaj_na_stanje.sql` | gazda dodaje robu na stanje (kasa grana) | da | da | ne |
| 5 | `migrations/20261202000000_preuzimam.sql` | šanker preuzima narudžbu | ne | da | ne |
| 6 | `migrations/20261202010000_storno.sql` | storno narudžbe sa razlogom | ne | da | ne |
| 7 | `migrations/20261202020000_vise_konobara.sql` | više konobara u smjeni, provjera stanja | ne | da | ne |
| 8 | `migrations/20261202030000_sef_smjene.sql` | šef smjene, zamjena šefa, završetak smjene konobara, prekidač u panelu superadmina | ne | da (dopune posebno: `izdanja/dev/9_…`, `10_…`, `11_zamjena_sefa.sql`) | ne |
| 9 | `migrations/20261203000000_uredjaj_i_prodaja_konobara.sql` | jedan uređaj po radniku u smjeni, odjava na serveru, rad bez šankera, prodaja po konobaru za gazdu | ne | da (`izdanja/dev/12_…`, 03.12.) | ne |
| 10 | `migrations/20261203010000_prodaja_konobara_svi_lokali.sql` | prodaja po konobaru i u lokalu sa jednim konobarom | da | ? (`izdanja/dev/13_…`) | ne |
| 11 | `migrations/20261203020000_statistika_konobara.sql` | statistika svakog konobara za gazdu (Radnici) | da | da (`izdanja/dev/14_…`, 03.12.) | ne |
| 12 | `migrations/20261204000000_nacin_rada.sql` | način rada lokala (obračun / kasa), bira se pri otvaranju kafića | da | da (`izdanja/dev/15_…`, 04.12.) | ne |

„Može ponovo: ne” znači da drugo pokretanje javlja grešku (npr. kolona već postoji). Zato prvo
pokrenite provjeru ispod.

Uz SQL, u **Edge Functions** na produkciji treba postaviti i funkciju
`functions/reset-owner-password/index.ts` (nova lozinka za gazdu iz panela superadmina).

## Provjera: šta produkcija već ima

U SQL Editoru produkcije pokrenite ovo. Svaki red sa `ne` treba pokrenuti, redom iz tabele iznad.

```sql
select '1 toceno_ml' as migracija,
  case when exists (select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'items' and column_name = 'unit')
  then 'da' else 'ne' end as ima
union all select '3 prodano_iz_narudzbi',
  case when exists (select 1 from pg_proc where proname = 'shift_ordered') then 'da' else 'ne' end
union all select '5 preuzimam',
  case when exists (select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'orders' and column_name = 'claimed_by')
  then 'da' else 'ne' end
union all select '6 storno',
  case when exists (select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'orders' and column_name = 'cancelled_at')
  then 'da' else 'ne' end
union all select '7 vise_konobara',
  case when exists (select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'venues' and column_name = 'kasa_mode')
  then 'da' else 'ne' end
union all select '8 sef_smjene',
  case when exists (select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'workers' and column_name = 'can_lead')
  then 'da' else 'ne' end
union all select '9 uredjaj_i_prodaja_konobara',
  case when exists (select 1 from pg_proc where proname = 'waiter_logout') then 'da' else 'ne' end
union all select '10 prodaja_konobara_svi_lokali',
  case when exists (select 1 from pg_proc where proname = 'admin_shift_workers'
    and prosrc like '%from public.orders o%') then 'da' else 'ne' end
union all select '11 statistika_konobara',
  case when exists (select 1 from pg_proc where proname = 'admin_worker_stats') then 'da' else 'ne' end
union all select '12 nacin_rada',
  case when exists (select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'venues' and column_name = 'work_mode')
  then 'da' else 'ne' end;
```

Migracije 2 i 4 nemaju svoju provjeru jer se smiju pokrenuti ponovo: pokreću se uvijek zajedno
sa 1, odnosno sa 3.

## Postupak na produkciji

1. **Kopija baze prije svega.** Supabase → Database → Backups, ili `pg_dump` (lozinku baze upisujete vi).
2. Pokrenite provjeru iznad.
3. Kad je lokal zatvoren, pokrenite redom migracije koje fale, svaku posebno.
4. Ponovo pokrenite provjeru: svi redovi trebaju biti `da`.
5. **Mire: način rada Kasa, bez više konobara.** Mire radi na Ademovoj kasa verziji (a963945),
   koja prodano već puni iz narudžbi i na telefonu ne pušta narudžbu bez robe. Isti način
   rada treba i na serveru (server tada provjerava stanje istom računicom). Prvo nađite lokal:
   ```sql
   select id, name, code, kasa_mode, work_mode from public.venues order by name;
   ```
   pa Miretov `id` upišite ovdje (samo jedan red smije biti promijenjen):
   ```sql
   update public.venues set work_mode = 'kasa', kasa_mode = false
   where id = 'MIRETOV-ID';
   ```
   Isto se može i u panelu superadmina nove aplikacije: ⋮ → „Način rada: Kasa”, a „Više
   konobara u smjeni” ostaje isključeno.
6. Provjerite da kod Mira sve radi kao i prije: prijava konobara, smjena, narudžbe, STANJE
   (prodano iz narudžbi), predaja, obračun kod gazde.
7. Tek onda nova verzija aplikacije za lokale koji je trebaju.
8. Lokalu kojem treba više konobara: panel superadmina → ⋮ → „Više konobara u smjeni”, pa gazda
   u Radnicima označi šefove smjene. Miretu to ne uključivati.
9. Ostali postojeći lokali ostaju „Obračun” (zadano). Novi kafić bira način pri otvaranju.

Isprobano 07.12.2026: Ademova kasa verzija (a963945) na DEV bazi sa svim migracijama 3–12,
lokal sa načinom rada Kasa i bez više konobara: cijela smjena, narudžbe, stanje, predaja i
obračun kod gazde rade kao prije.

Zbirni fajl sa svim migracijama 3–12 redom: `izdanja/produkcija_kasa.sql` (pravi se skriptom
ispod; `izdanja/` se ne šalje na GitHub).

```powershell
python tool/za_produkciju.py
```
