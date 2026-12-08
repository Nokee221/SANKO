# Popravke po izvještaju testiranja grane `nacin-rada`

**Izvještaj:** `IZVJESTAJ_nacin-rada_2026-12-07.md` (Adem, 07.–08.12.2026., 23 buga)
**Grana:** `nacin-rada` (ništa nije spojeno u `main`; popravke commitane u 3c64b04, nije pushano)
**Datum popravki:** 08.12.2026.
**Automatski testovi:** `flutter analyze` bez upozorenja, svih **136** testova prolazi (bilo 117, dodano 19 novih, 3 dopunjena); provjera svih bugova: `python tool/provjeri_bugove.py`

Redoslijed popravki (po izvještaju): **21 → 3 → 1 → 2** prije produkcije (prvi krug), zatim
**4–10 i 22** prije uključivanja više konobara (drugi krug), pa **11–20 i 23** (treći krug).
Svih 23 buga su popravljena.

---

## Stanje svih bugova

| # | Nalaz | Težina | Stanje | Gdje je popravka |
|---|---|---|---|---|
| 21 | Jedna odbijena smjena blokira slanje svih kasnijih | Kritična | **popravljeno** | aplikacija |
| 3 | Poslije preuzimanja smjene stari šef i dalje radi kao šef | Visoka | **popravljeno** | aplikacija |
| 1 | Narudžba poslije zaključenja smjene se gubi | Visoka | **popravljeno** | server (migracija 13) + aplikacija |
| 2 | Storno narudžbe koju je šank već završio | Visoka | **popravljeno** | server (migracija 13) + aplikacija |
| 4 | Isti radnik na dva uređaja | Srednja | **popravljeno** | server (migracija 14) + aplikacija |
| 5 | Poslije odjave radnik ostaje prijavljen na serveru | Srednja | **popravljeno** | aplikacija |
| 6 | Uređaj ne vidi smjenu koju je otvorio drugi radnik | Srednja | **popravljeno** | aplikacija |
| 7 | Konobar ne može poništiti „Završi moju smjenu” | Srednja | **popravljeno** (povratak u smjenu) | server (migracija 14) + aplikacija |
| 8 | „Više konobara” se može mijenjati usred smjene | Srednja | **popravljeno** | server (migracija 14) |
| 9 | „Moje narudžbe” / „Moja prodaja” po danu, ne po smjeni | Srednja | **popravljeno** | aplikacija |
| 10 | Telefon ne vidi robu koju gazda doda tokom smjene | Srednja | **popravljeno** | aplikacija |
| 22 | Obračun: predaja ne poredi narudžbe sa prebrojanim | Srednja | **popravljeno** | aplikacija |
| 11 | Šank ne zna da je narudžba stornirana | Niska | **popravljeno** | server (migracija 15) + aplikacija |
| 12 | Storno se nudi za narudžbu iz zaključene smjene | Niska | **popravljeno** (uz bug 9) | aplikacija |
| 13 | Šank i „U toku” vuku narudžbe iz prethodnih smjena | Niska | **popravljeno** | aplikacija |
| 14 | Brojevi narudžbi kreću od 1 u ponoć | Niska | **popravljeno** | server (migracija 15) |
| 15 | Poruka prethodnog radnika ostaje na uređaju | Niska | **popravljeno** | aplikacija |
| 16 | Desktop: tastatura i miš | Niska | **popravljeno** | aplikacija |
| 17 | Pločica artikla nije siva odmah poslije narudžbe | Niska | **popravljeno** | aplikacija |
| 18 | „Dodaj na stanje”: „Sada na stanju” nije trenutno stanje | Niska | **popravljeno** (tekst) | aplikacija |
| 19 | Stornirane narudžbe su pod „Gotove” | Kozmetika | **popravljeno** | aplikacija |
| 20 | Negativno „Za predati” | Kozmetika | **popravljeno** (tekst) | aplikacija |
| 23 | Obračun: negativan iznos na STANJU bez upozorenja | Niska | **popravljeno** | aplikacija |

**Otvoreno iz izvještaja („Rizici”):** rizik 2, da „Šefa danas nema: otvaram kao zamjena” može
kliknuti svaki konobar bez odobrenja gazde, je vaša odluka; nije mijenjano. Rizik 1 (prijava na
dva uređaja prije ulaska u smjenu) sada pokriva bug 4: drugi uređaj pusti smjenu čim je
radnik nastavi drugdje.

---

## Bug 21 — jedna odbijena smjena blokira sve kasnije (KRITIČNA)

**Šta je bilo:** telefon je slao neposlane smjene u petlji, a greška servera za prvu smjenu je
prekidala slanje svih ostalih. Smjena koju server trajno odbija („Smjena ne postoji ili nije
vaša”) ostajala je zauvijek kao neposlana, pa ni nove smjene ni odjava nisu prolazile.

**Šta je promijenjeno (samo aplikacija):**
- `lib/sync/waiter_sync.dart`: `pushNow()` šalje svaku smjenu posebno (`_pushOne`); greška jedne
  smjene se pamti, a slanje ide dalje na sljedeću. Bez interneta se staje kao i prije.
- Greška sada kaže na koju se smjenu odnosi: „Smjena 6 od 07.12.2026. nije primljena: …”.
- Smjenu koju server odbije sa „ne postoji ili nije vaša” (kod `42501`) telefon provjeri
  (`_releaseRejected`):
  - smjene na serveru više nema (gazda je obrisao) → telefon je pusti i pokaže poruku
    „Smjene N od … više nema na serveru…”;
  - smjena postoji, ali više nije radnikova (preuzeo je drugi šef) → telefon je pusti i pokaže
    poruku (vidi bug 3);
  - smjena je ipak radnikova (npr. istekla prijava, isti kod 42501) → ništa se ne briše, greška
    ostaje vidljiva kao i prije.
- `lib/data/errors.dart`: `SankoException` nosi i kod greške servera (`code`, `notYours`).
- `lib/sync/supabase_errors.dart`: kod greške se prenosi iz Supabase odgovora.
- `lib/data/repository.dart`: `dirtyShifts()` vraća smjene redom otvaranja (`ORDER BY opened_at`).

**Utiče na Mireta:** ne dok ne dobije novu aplikaciju. Ista petlja postoji u a963945, ali kod
Mira nema preuzimanja smjene, pa je okidač rijedak.

**Telefon koji je već u tom stanju** (Kenanov emulator): poslije instalacije nove verzije, pri
prvom slanju stara Smjena 6 se pusti uz poruku, a kasnije smjene se šalju normalno. Brisanje
podataka aplikacije više nije potrebno.

**Automatski test:** `test/sync_test.dart` → „smjena koju server odbija ne blokira slanje sljedeće smjene”.

**Ručni test (DEV):**
1. Na Kenanovom emulatoru (ostavljen u stanju iz izvještaja) instalirati novu verziju i prijaviti Kenana.
2. Očekivano: žuta poruka o Smjeni 6, nema crvene greške „Server je odbio slanje”.
3. Gazda u Obračunu: Smjena 2 od 08.12. više nije „u toku” sa 0,00 KM (ili je već zaključena od gazde).
4. Kenan se odjavi i prijavi na računaru: nema poruke „Već ste prijavljeni…” (bug 5).

---

## Bug 3 — stari šef i dalje radi kao šef poslije preuzimanja (VISOKA)

**Šta je bilo:** telefon zamjene šefa je saznavao za preuzimanje samo kad se početni ekran šefa
ponovo otvori, i to dok je smjena još otvorena. Unosi poslije preuzimanja su se gubili, a
smjena je ostajala zauvijek neposlana (okidač za bug 21 i bug 5).

**Šta je promijenjeno (samo aplikacija):**
- Pri slanju unosa: odbijanje `42501` za smjenu koja postoji znači da ju je preuzeo drugi šef.
  Telefon odmah pusti smjenu i pokaže: „Smjenu N od … preuzeo je drugi šef. Ako je još otvorena,
  vi ste u njoj kao konobar. Ulaz i rashod koje ste unijeli poslije preuzimanja nisu uračunati;
  javite šefu smjene.”
- Pri osvježavanju (⟳ i automatski svakih 30 s): `refresh()` za svoju otvorenu smjenu traži smjenu
  sa servera; ako je server ne da (`42501`), telefon je pusti isto kao iznad. Zato telefon
  primijeti preuzimanje i bez novog unosa, najkasnije za 30 s.
- `lib/ui/waiter/waiter_gate.dart`: ako je Obračun (ili Rashod, Ulaz…) otvoren u trenutku
  puštanja smjene, telefon se vrati na početni ekran, gdje je poruka i „Uđi u smjenu”.

**Utiče na Mireta:** ne (Mire nema više konobara ni preuzimanja).

**Automatski testovi:** `test/kasa_test.dart` → „telefon kojem je smjena preuzeta pušta je pri
slanju unosa” i „… pri osvježavanju”.

**Ručni test (DEV, više konobara uključeno):**
1. Kenan na telefonu otvori smjenu kao zamjena („Šefa danas nema”), unese rashod 3 KM.
2. Bakir na računaru preuzme smjenu.
3. Kenan na telefonu unese rashod 2 KM (ili samo sačeka do 30 s, ili klikne ⟳).
4. Očekivano: Kenanov telefon se vrati na početni ekran sa porukom „preuzeo je drugi šef”,
   Kenan je u smjeni kao konobar i može kucati. Rashod 3 KM je u Bakirovoj smjeni, 2 KM nije.
5. Bakir zaključi smjenu; Kenan se odjavi i prijavi na drugom uređaju bez greške.

---

## Bug 1 — narudžba poslije zaključenja smjene se gubi (VISOKA)

**Šta je bilo:** u načinu Kasa narudžba poslana kad nema otvorene smjene (gazda ili šef je upravo
zaključio) bila je primljena, ali nije pripadala nijednoj smjeni: ni pare ni roba.

**Šta je promijenjeno:**
- **Server**, nova migracija `supabase/migrations/20261208000000_ispravke_izvjestaja.sql`
  (DEV: `izdanja/dev/16_ispravke_izvjestaja.sql`): `place_order` u načinu rada `kasa` odbija
  narudžbu kad lokal nema otvorene smjene, kod greške `SK021`, poruka „Smjena je zaključena,
  narudžba nije primljena. Započnite novu smjenu, pa pošaljite narudžbu ponovo.” Red smjene se
  zaključava (`for share`), pa narudžba i zaključenje u istom trenutku ne mogu proći oboje.
  Ponovno slanje iste narudžbe (bez interneta) i dalje samo vraća već primljenu.
- Način rada **Obračun** ostaje kao prije (narudžba prolazi; roba se broji na kraju smjene).
- **Aplikacija:** na grešku `SK021` telefon odmah osvježi smjenu, pa pokupi da je zaključena i
  početni ekran nudi novu smjenu.

**Utiče na Mireta — DA (namjerno):** Mire je na načinu Kasa. Poslije migracije 13, kad gazda
zaključi smjenu sa računara, a konobar još pošalje narudžbu, a963945 pokaže poruku servera
„Smjena je zaključena, narudžba nije primljena…” umjesto da se narudžba tiho izgubi. Konobar
započne novu smjenu i pošalje ponovo.

**Automatski test:** `test/kasa_test.dart` → „narudžba bez otvorene smjene se ne prima u načinu
kasa”. (U `test/orders_test.dart` narudžbe „sa drugog telefona” sada prvo otvore smjenu, kao u
stvarnom radu.)

**Ručni test (DEV) — nova aplikacija:**
1. Konobar otvori smjenu na telefonu. Gazda u Obračunu zaključi smjenu.
2. Konobar pošalje narudžbu 2× COCA COLA.
3. Očekivano: „Narudžba nije poslana. Smjena je zaključena…”; početni ekran ubrzo nudi novu
   smjenu. Narudžba se ne pojavi na šanku.
4. Isto sa više konobara: šef zaključi, drugi konobar pošalje narudžbu → ista poruka.

**Ručni test (DEV) — Mirina verzija a963945 (obavezno prije produkcije):**
1. Pokrenuti kopiju a963945 na DEV bazi (kao 07.12.), lokal na Kasa, bez više konobara.
2. Konobar otvori smjenu, gazda je zaključi sa računara, konobar pošalje narudžbu.
3. Očekivano: a963945 javi da narudžba nije poslana sa porukom servera; konobar započne novu
   smjenu i narudžba tada prolazi. Ostatak rada (stanje, predaja, obračun) kao prije.

---

## Bug 2 — storno narudžbe koju je šank već završio (VISOKA)

**Šta je bilo:** konobar je mogao stornirati posluženu narudžbu: roba se vraćala na stanje,
iznos nestajao iz prodaje, a pare su mogle ostati kod konobara.

**Šta je promijenjeno:**
- **Server** (ista migracija 13), `cancel_order`:
  - narudžbu poslije „Gotovo” stornira samo **šef otvorene smjene** (u lokalu sa jednim
    konobarom to je taj konobar);
  - šef smjene smije stornirati i narudžbu drugog konobara iz svoje smjene;
  - konobar svoju narudžbu stornira kao i prije, dok je šank nije završio;
  - narudžba iz zaključene smjene: i dalje samo gazda ispravkom obračuna.
- **Aplikacija:** u „Moje narudžbe” dugme „Storniraj” za posluženu narudžbu vidi samo telefon
  koji vodi smjenu. Gazda u Obračunu → Storno vidi crvenu oznaku „Stornirano poslije
  posluživanja (gotovo HH:MM)”.

**Utiče na Mireta:** ne. Ademova a963945 nema storno.

**Automatski test:** `test/kasa_test.dart` → „posluženu narudžbu stornira samo šef smjene”.

**Ručni test (DEV, više konobara):**
1. Kenan (konobar) pošalje narudžbu, šanker Adem je označi „Gotovo”.
2. Kenan u „Moje narudžbe → Gotove”: nema dugmeta „Storniraj”.
3. Narudžba koja još čeka na šanku: Kenan je može stornirati kao i prije.
4. Gazda u Obračunu: storno poslužene narudžbe (ako ga uradi šef) ima crvenu oznaku.

---

# Drugi krug: bugovi 4–10 i 22

## Bug 4 — isti radnik na dva uređaja (SREDNJA)

**Šta je bilo:** Kenan je smjenu nastavio na računaru, a stari telefon je i dalje primao unose;
tek pri slanju je javio da je smjena nastavljena drugdje, a rashod od 5 KM se izgubio.

**Šta je promijenjeno:**
- **Server**, nova migracija `supabase/migrations/20261208010000_ispravke_izvjestaja_2.sql`
  (DEV: `izdanja/dev/17_ispravke_izvjestaja_2.sql`): nova funkcija `shift_on_this_device`
  javlja vodi li ovaj uređaj još smjenu prijavljenog radnika. Samo čita.
- **Aplikacija** (`waiter_sync.dart`, `refresh()`): pri svakom osvježavanju (⟳, svakih 30 s,
  otvaranje STANJA, Ulaza i sada i **Rashoda**) telefon pita server. Ako je smjena nastavljena
  na drugom uređaju, telefon je pusti **prije** novog unosa i pokaže: „Prijavljeni ste na
  drugom uređaju i smjena N od … se sada vodi tamo. Nastavite na tom uređaju, a ovdje se
  odjavite.” Ekran se vrati na početni.
- Baza bez migracije 14: aplikacija radi kao do sada (saznaje tek pri slanju).

**Ostaje:** ako konobar unese nešto u istih ~30 s u kojima je smjena prešla na drugi uređaj,
taj unos se i dalje ne uračunava (poruka to kaže). Telefon ne odjavljuje radnika sam; ako
ovdje klikne „Započni smjenu”, smjena se vraća na ovaj uređaj, kao i prije.

**Utiče na Mireta:** ne (a963945 ne zove novu funkciju).

**Automatski test:** `test/kasa_test.dart` → „telefon pušta smjenu koju je isti radnik nastavio
na drugom uređaju”.

**Ručni test (DEV, lokal sa jednim konobarom):**
1. Kenan otvori smjenu na telefonu, unese rashod 3 KM (pošalje se).
2. Kenan se prijavi na računaru i nastavi smjenu tamo.
3. Na telefonu klikne ⟳ (ili otvori Rashod, ili sačeka 30 s).
4. Očekivano: telefon pokaže poruku „Prijavljeni ste na drugom uređaju…” i više ne nudi unos
   u tu smjenu. Rashod 3 KM je u smjeni na računaru.

---

## Bug 5 — odjava ne briše prijavu na serveru (SREDNJA)

**Prvi krug:** glavni uzrok (smjena koja zauvijek ostaje neposlana zbog bugova 3 i 21) je riješen.

**Drugi krug (aplikacija):**
- Odjava više ne ostavlja prijavu na serveru zbog unosa koje server ne prima. Takvi unosi
  ostaju na telefonu i šalju se kad se isti radnik ponovo prijavi na tom telefonu.
- Bez interneta prijava na serveru ostaje kao i prije, da se neposlano pošalje samo čim se
  veza vrati.
- Prije odjave na dugme (ikona u zaglavlju) telefon prvo pošalje sve, pa ako nešto nije stiglo,
  pita: „Nije sve poslano” sa razlogom (nema veze, ili greška servera po smjeni) i dugmetom
  „Odjavi se ipak”.
- Poruka „Već ste prijavljeni u ovoj smjeni na drugom uređaju” već kaže šta da se radi
  („Odjavite se tamo, ili neka gazda u Radnicima klikne Odjavi sa uređaja”).

**Automatski test:** `test/kasa_test.dart` → „prije odjave telefon javlja šta nije poslano”.

**Ručni test (DEV):**
1. Konobar u smjeni isključi internet, unese rashod 2 KM i klikne odjavu.
2. Očekivano: pitanje „Nije sve poslano… Nema veze sa serverom…”. „Odjavi se ipak” odjavi.
3. Uključi internet: rashod stiže na server u roku od 30 s (gazda ga vidi).

---

## Bug 6 — uređaj ne vidi smjenu koju je otvorio drugi radnik (SREDNJA)

**Šta je bilo:** šef (Bakir) sa ekranom „Nema otvorene smjene” nije vidio smjenu koju je
otvorio Kenan; ni ⟳ ni „Započni smjenu” nisu pomagali.

**Šta je promijenjeno (samo aplikacija, `kasa_screens.dart`, `waiter_gate.dart`):**
- Ekran „Nema otvorene smjene” se sada sam osvježava svakih 10 s i za šefa (ranije samo za
  konobara).
- ⟳ u zaglavlju ponovo učita i smjenu lokala sa servera.
- Kad „Započni smjenu” ne uspije (npr. „Smjenu još nije zaključio/la Kenan”), ekran se odmah
  osvježi i pokaže otvorenu smjenu.
- Šef vidi otvorenu smjenu sa „Uđi u smjenu N” i odmah ispod **„Ja sam šef ove smjene: preuzmi
  od Kenan”**: ne mora prvo ući kao konobar.

**Utiče na Mireta:** ne (samo lokal sa više konobara).

**Automatski test:** `test/kasa_test.dart` → „šef vidi smjenu koju je drugi otvorio i preuzima
je odmah”.

**Ručni test (DEV, više konobara, Bakir i Kenan označeni kao šefovi):**
1. Bakir prijavljen na računaru, vidi „Nema otvorene smjene”.
2. Kenan na telefonu otvori smjenu.
3. Bakir klikne ⟳ (ili sačeka 10 s): vidi „Uđi u smjenu” i „Ja sam šef ove smjene: preuzmi od Kenan”.
4. Bakir preuzme: vodi stanje, Kenan je u smjeni kao konobar.

---

## Bug 7 — konobar ne može poništiti „Završi moju smjenu” (SREDNJA)

**Odluka (može se promijeniti):** konobar se može sam vratiti u smjenu dok je smjena otvorena.
Prijedlog iz izvještaja „ponovno pridruživanje briše završetak” je najjednostavniji i ne traži
šefa. Ako želite da samo šef vraća konobara, javite.

**Šta je promijenjeno:**
- **Server** (migracija 14): `join_shift` za konobara koji je završio briše `finished_at`.
- **Aplikacija:** konobar koji je završio poslije prijave vidi dugme **„Završio sam greškom:
  vrati me u smjenu”** (pita za potvrdu), pa opet kuca narudžbe. Na kraju ponovo „Završi moju
  smjenu”.
- Baza bez migracije 14: dugme javi „Server još ne dozvoljava povratak u smjenu”.

**Utiče na Mireta:** ne.

**Automatski testovi:** `test/kasa_test.dart` → „konobar se vraća u smjenu koju je završio
greškom” (server) i „konobar koji je završio greškom vraća se u smjenu” (ekran).

**Ručni test (DEV, više konobara):** konobar uđe, „Završi moju smjenu” (odjavi se), prijavi se
ponovo, „vrati me u smjenu” → „Nova narudžba” radi. Gazda u Obračunu vidi „Nije kliknuo Završi
smjenu” dok ponovo ne završi.

---

## Bug 8 — „Više konobara u smjeni” se mijenja usred smjene (SREDNJA)

**Šta je promijenjeno:** **server** (migracija 14): `vendor_set_kasa_mode` odbija promjenu dok
lokal ima otvorenu smjenu, isto kao način rada: „Lokal ima otvorenu smjenu. Više konobara u
smjeni se mijenja kad se smjena zaključi.” Panel superadmina tu poruku već prikazuje.

**Utiče na Mireta:** ne (prekidač se kod Mira ne dira dok je smjena otvorena).

**Ručni test (DEV):** dok lokal ima otvorenu smjenu, superadmin ⋮ → „Više konobara u smjeni”:
poruka i prekidač ostaje isti. Poslije zaključenja promjena prolazi.

---

## Bug 9 — „Moje narudžbe” i „Moja prodaja” po danu, ne po smjeni (SREDNJA)

**Šta je promijenjeno (samo aplikacija):** „Moje narudžbe” (i iz ekrana Narudžba) i „Moja
prodaja” u otvorenoj smjeni sada koriste `my_shift_orders` (samo ta smjena, i kad pređe
ponoć), isto kao početni ekran. Bez smjene (npr. šanker) ostaje „danas”, kao i prije.
Uz to se narudžbe iz ranije smjene više ne nude za storno (veći dio buga 12).

**Utiče na Mireta:** ne (funkcija na serveru već postoji, migracija 7).

**Ručni test (DEV):** isti konobar ima dvije smjene istog dana; u drugoj „Moja prodaja” pokazuje
samo drugu smjenu i slaže se sa „Prodano u smjeni” na početnom ekranu.

---

## Bug 10 — telefon ne vidi robu koju gazda doda tokom smjene (SREDNJA)

**Šta je promijenjeno (samo aplikacija):** prije provjere stanja u Narudžbi (način Kasa) telefon
koji vodi smjenu preuzme smjenu sa servera (`_importOpenShift`), pa vidi i robu koju je gazda
dodao preko „Dodaj na stanje”. Bez interneta ostaje stanje sa telefona, a server ionako
provjerava narudžbu.

**Utiče na Mireta:** ne dok ne dobije novu aplikaciju.

**Automatski test:** `test/kasa_test.dart` → „provjera stanja na telefonu vidi robu koju je
gazda dodao”.

**Ručni test (DEV, Kasa):** SPRITE 44; gazda doda +10; konobar odmah (bez ⟳) tapne SPRITE: korpa
ide do 54.

---

## Bug 22 — obračun: predaja ne poredi narudžbe sa prebrojanim (SREDNJA)

**Šta je promijenjeno (samo aplikacija):**
- **Predaja** (način Obračun): ispod „Šank” je i red **„Šank po narudžbama”** (sve narudžbe
  smjene sa svih telefona, po cijenama smjene). Kad se razlikuje od prebrojanog, crvena napomena:
  „Po narudžbama 171,00 KM, po prebrojanom stanju 146,00 KM: razlika 25,00 KM. Naručeno je više
  nego što fali na stanju: provjerite brojanje i ulaz robe. Za predaju važi prebrojano stanje;
  razliku vidi i gazda.” Isto piše i u dijalogu „Zaključiti smjenu?”.
- **Gazda u Obračunu**, kartica „prodaja konobara” zaključene smjene: crveni red „Po narudžbama
  X, po prebrojanom stanju Y: razlika Z (…)” kad se razlikuju.
- U načinu Kasa se ne prikazuje (tamo je prodano baš iz narudžbi).

**Utiče na Mireta:** ne (Mire je na Kasa; a963945 ovo nema).

**Automatski test:** `test/kasa_test.dart` → „obračun: predaja zna koliko je naručeno u smjeni”.

**Ručni test (DEV, Obračun):** narudžbe za 171 KM, prebrojano stanje daje 146 KM → na predaji
crvena napomena sa razlikom 25 KM; poslije zaključenja gazda vidi isti red u Obračunu.

---

# Treći krug: bugovi 11–20 i 23

## Bug 11 — šank ne zna da je narudžba stornirana

- **Server** (nova migracija 15, `supabase/migrations/20261208020000_ispravke_izvjestaja_3.sql`,
  DEV `izdanja/dev/18_ispravke_izvjestaja_3.sql`): nova funkcija `bar_cancelled` vraća narudžbe
  stornirane poslije datog vremena. Samo čita.
- **Aplikacija** (`sank_screen.dart`): kad narudžba nestane sa šanka, a ovaj šank je nije
  završio, šank pita server. Ako je stornirana: vibracija i crvena poruka 10 s, na primjer
  „Narudžba 8 stornirana: Gost otišao”.
- Baza bez migracije 15: šank radi kao do sada, bez poruke.

**Ručni test:** šanker klikne „Preuzimam” na narudžbi; konobar je stornira sa razlogom → šanker
za ~4 s vidi crvenu poruku sa razlogom.

## Bug 12 — storno za narudžbu iz zaključene smjene

Riješeno uz bug 9: „Moje narudžbe” u smjeni pokazuju samo tu smjenu, pa se stare narudžbe
(i dugme „Storniraj” za njih) više ne vide.

## Bug 13 — šank i „U toku” vuku narudžbe iz prethodnih smjena

- „U toku” je riješeno uz bug 9.
- **Šank** (samo aplikacija): kad lokal ima otvorenu smjenu, šank pokazuje samo narudžbe od
  njenog početka. Smjenu provjerava svakih 30 s. Bez otvorene smjene pokazuje sve kao prije.
  Stare nezavršene narudžbe ostaju u bazi, samo se ne prikazuju.

**Ručni test:** narudžba u smjeni 1 ostane nezavršena; smjena se zaključi i otvori nova → šank
prikazuje samo narudžbe nove smjene.

## Bug 14 — brojevi narudžbi kreću od 1 u ponoć

- **Server** (migracija 15): dok je smjena otvorena, narudžba dobija dan smjene (`business_date`
  smjene), pa brojevi idu dalje i poslije ponoći. Bez otvorene smjene: današnji dan kao prije.
  Pravilo „jedan broj po danu” u bazi ostaje isto, pa se brojevi ne mogu sudariti.
- Ista migracija: stara „Moje narudžbe” (`waiter_orders`, koristi je a963945) u otvorenoj smjeni
  vraća narudžbe od početka smjene, ne od ponoći.
- Statistika konobara (po danu) narudžbu poslije ponoći sada broji u dan smjene, isto kao obračun.

**Utiče na Mireta — DA (namjerno, nabolje):** u smjeni preko ponoći brojevi ne kreću od 1, a
„Moje narudžbe” ne gube narudžbe prije ponoći. Isprobati sa a963945 na DEV-u.

**Ručni test:** smjena otvorena prije ponoći, narudžbe prije i poslije ponoći → brojevi idu
redom (npr. 7, 8, 9), nema druge „Narudžba 1”.

## Bug 15 — poruka prethodnog radnika ostaje na uređaju

Aplikacija pamti za kojeg radnika je poruka nastala. Kad se na isti uređaj prijavi drugi radnik,
poruka se briše. Automatski test: dopuna testa za bug 4 u `test/kasa_test.dart`.

## Bug 16 — desktop: tastatura i miš

- PIN prima cifre (i numerički dio tastature) i Backspace sa tastature, bez obzira na fokus, dok
  je ekran za PIN na vrhu.
- Enter potvrđuje kod lokala (kad ima 6 znakova).
- Na šanku otvorena kartica ima zeleno dugme **„Gotovo”**; povlačenje i dalje radi.

**Ručni test (Windows):** na PIN ekranu otkucati PIN tastaturom; kod lokala potvrditi Enterom;
na šanku otvoriti karticu i kliknuti „Gotovo”.

## Bug 17 — pločica artikla nije siva odmah poslije narudžbe

Poslije uspješnog slanja poslano se odmah oduzme od stanja u Narudžbi (pločica bez robe odmah
posivi), pa se tačno stanje učita sa servera. Automatski test: dopuna testa „artikal kojeg nema
na stanju ne može se naručiti” u `test/orders_test.dart`.

## Bug 18 — „Dodaj na stanje”: „Sada na stanju”

Tekst je sada tačan: „Po zadnjem brojanju: 44 kom (prodano u smjeni u toku nije oduzeto)”. Pravo
stanje usred smjene gazdina aplikacija ne zna bez narudžbi; može se dodati kasnije ako treba.

## Bug 19 — stornirane narudžbe pod „Gotove”

Kartica se zove „Gotove/storno (N)”.

## Bug 20 — negativno „Za predati”

Kad je rashod veći od prodaje, predaja piše „Rashod je veći od prodaje za 2,00 KM” umjesto
„Za predati: −2,00 KM”. Uz predano 0,00 KM piše „Tačno” umjesto „Višak 2,00 KM”. Isto važi za
dijalog zaključenja i ekran poslije zaključenja. Brojevi koje vidi gazda se ne mijenjaju.

**Ručni test:** šank 3,00, rashod 5,00, predano 0 → nema riječi „višak”.

## Bug 23 — negativan iznos na STANJU bez upozorenja

U načinu Obračun, kad se upiše više nego što je bilo (npr. bilo 42, upisano 50), odmah se
pojavi pitanje: „Više nego što je bilo? COCA COLA: bilo je 42, a upisano je 50. Da li je stigla
roba koja nije upisana u ULAZ?…” sa „Upiši ipak” ili „Odustani”.

**Ručni test:** STANJE, COCA COLA bilo 42, upisati 50 → pitanje; „Odustani” ne upisuje ništa.

---

## Za produkciju (ŠANKO)

- Migracija **15** (treći krug): `supabase/migrations/20261208020000_ispravke_izvjestaja_3.sql`,
  upisana u `ZA_PRODUKCIJU.md` (provjera „15 ispravke_izvjestaja_3”), `PROMJENE_BAZE.md` i
  `tool/za_produkciju.py`. Zbirni fajl `izdanja/produkcija_kasa.sql` sada ima **13 migracija
  (3–15)**. **Malo mijenja rad Mira** (bug 14, nabolje): isprobati sa a963945 na DEV-u.
- Migracija **14** (drugi krug): `supabase/migrations/20261208010000_ispravke_izvjestaja_2.sql`,
  upisana u `ZA_PRODUKCIJU.md` (provjera „14 ispravke_izvjestaja_2”), `PROMJENE_BAZE.md` i
  `tool/za_produkciju.py`. Ne mijenja rad Mira. Može se pokrenuti ponovo.
- Migracija **13** (prvi krug): `supabase/migrations/20261208000000_ispravke_izvjestaja.sql`, upisana u
  `supabase/ZA_PRODUKCIJU.md` (tabela, provjera „13 ispravke_izvjestaja”, napomena za Mireta),
  `supabase/PROMJENE_BAZE.md` i `tool/za_produkciju.py`. Zbirni fajl
  `izdanja/produkcija_kasa.sql` (vidi gore).
- Pokreće se **poslije** `20261204000000_nacin_rada.sql` (koristi `venues.work_mode`).
- Može se pokrenuti ponovo (samo `create or replace`, dozvole ostaju).
- Prije produkcije: test sa a963945 na DEV (vidi bug 1).

## Za DEV bazu

U SQL Editoru DEV baze (`jobfjsfmpjzrakkoptis`):
1. `izdanja/dev/16_ispravke_izvjestaja.sql` (prvi krug), **pokrenuto 08.12.**
2. `izdanja/dev/17_ispravke_izvjestaja_2.sql` (drugi krug, bugovi 4, 7, 8), **pokrenuto 08.12.**
3. `izdanja/dev/18_ispravke_izvjestaja_3.sql` (treći krug, bugovi 11 i 14), **pokrenuto 08.12.**

DEV baza ima sve migracije 3–15. Prije produkcije ostaje test Mirine verzije a963945 na DEV-u
(migracije 13 i 15 namjerno mijenjaju njen rad).

## Kako ponovo pokrenuti testove

```powershell
flutter analyze
```

```powershell
flutter test
```

Očekivano: „No issues found!” i „All tests passed!” (136 testova).

## Kako provjeriti sve bugove odjednom

Svaki automatski test buga počinje sa „Bug N:” (npr. „Bug 4 i 15: …”). Testovi su u
`test/sync_test.dart`, `test/kasa_test.dart`, `test/orders_test.dart` i
`test/izvjestaj_test.dart`.

**1. Aplikacija (na računaru, bez baze):**

```powershell
python tool/provjeri_bugove.py
```

Skripta pokrene sve testove bugova i ispiše tabelu bugova 1–23: „OK (N testova)”, „NIJE OK”
(sa nazivom testa koji je pao), „samo SQL test na DEV bazi” ili „ručno”. Na kraju piše
„SVE U REDU” ili „NIJE SVE U REDU”. Stanje 08.12.: svih 21 automatski pokrivenih bugova OK.

**2. Server (samo DEV baza):** u SQL Editoru DEV baze (`jobfjsfmpjzrakkoptis`) pokrenuti
cijeli fajl `supabase/testovi/test_ispravke_izvjestaja.sql`. Napravi probni lokal, prođe kroz
bugove 1, 2, 4, 7, 8, 9, 11 i 14 i rezultat javi **kao grešku** „TEST ZAVRŠEN: SVE OK”, sa po
jednim redom za svaki bug. Greška je namjerna: poništi sve što je test napravio, pa u bazi ne
ostaje ništa. Bug 8 treba superadmina na DEV-u (inače „PRESKOČENO”). **Ne pokretati na
produkciji.**

Stanje 08.12. na DEV bazi: „TEST ZAVRŠEN: SVE OK”, svih 9 provjera OK (bugovi 1 ×2, 2, 4, 7, 8,
9, 11, 14).

**3. Ručno:** bug 18 (samo tekst u gazdinoj aplikaciji, vidi gore), plus ručni testovi kod
bugova 1, 20 i 23 ako se želi provjera na pravom uređaju.

Aplikacija na DEV bazi (traka „DEV BAZA”):

```powershell
flutter run -d windows --dart-define=SANKO_DB=dev
```

## Promijenjeni fajlovi

| Fajl | Promjena |
|---|---|
| **Prvi krug** | |
| `lib/data/errors.dart` | kod greške servera u `SankoException` |
| `lib/sync/supabase_errors.dart` | prenosi kod greške |
| `lib/data/repository.dart` | `dirtyShifts` redom otvaranja |
| `lib/sync/waiter_sync.dart` | slanje smjena posebno, puštanje odbijene/preuzete smjene, SK021 |
| `lib/ui/waiter/waiter_gate.dart` | povratak na početni kad se smjena pusti |
| `lib/ui/waiter/narudzba_screen.dart` | „Storniraj” za posluženu samo šef |
| `lib/ui/admin/obracun_page.dart` | oznaka „Stornirano poslije posluživanja” |
| `supabase/migrations/20261208000000_ispravke_izvjestaja.sql` | nova migracija (bug 1 i 2) |
| `supabase/ZA_PRODUKCIJU.md`, `supabase/PROMJENE_BAZE.md`, `tool/za_produkciju.py` | migracija 13 |
| `test/support/fake_backend.dart` | test server kao pravi: kodovi 42501/SK021, pravila storna |
| `test/sync_test.dart`, `test/kasa_test.dart`, `test/orders_test.dart` | novi testovi |
| `tool/md_u_pdf.py` | pravi PDF iz ovog fajla |
| **Drugi krug** | |
| `lib/sync/waiter_sync.dart` | provjera uređaja (bug 4), odjava i `unsentBeforeLogout` (bug 5), osvježavanje smjene pred provjeru stanja (bug 10), `orderedAmount` (bug 22) |
| `lib/sync/waiter_backend.dart`, `lib/sync/supabase_waiter_backend.dart` | `shiftOnThisDevice` |
| `lib/ui/waiter/scope.dart`, `waiter_gate.dart` | pitanje prije odjave, ⟳ i Rashod osvježavaju, ⟳ učitava smjenu lokala |
| `lib/ui/waiter/kasa_screens.dart` | osvježavanje i za šefa, preuzmi bez ulaska, vrati me u smjenu (bugovi 6, 7) |
| `lib/ui/waiter/narudzba_screen.dart`, `worker_home.dart` | „Moje narudžbe” po smjeni (bug 9) |
| `lib/ui/waiter/predaja_screen.dart` | šank po narudžbama na predaji (bug 22) |
| `lib/ui/admin/obracun_page.dart` | razlika narudžbe/prebrojano kod gazde (bug 22) |
| `supabase/migrations/20261208010000_ispravke_izvjestaja_2.sql` | nova migracija 14 (bugovi 4, 7, 8) |
| `test/support/fake_backend.dart`, `test/kasa_test.dart` | 7 novih testova |
| **Treći krug** | |
| `lib/ui/waiter/sank_screen.dart` | poruka o stornu (11), samo trenutna smjena (13), dugme „Gotovo” (16) |
| `lib/sync/waiter_sync.dart`, `waiter_backend.dart`, `supabase_waiter_backend.dart` | `cancelledSince` / `bar_cancelled` (11), poruka po radniku (15) |
| `lib/ui/waiter/pin_screen.dart`, `number_pad.dart`, `venue_code_screen.dart` | tastatura za PIN, Enter za kod (16) |
| `lib/ui/waiter/narudzba_screen.dart` | pločica odmah siva (17), „Gotove/storno” (19) |
| `lib/ui/admin/items_page.dart` | tekst u „Dodaj na stanje” (18) |
| `lib/ui/waiter/predaja_screen.dart`, `waiter_gate.dart` | rashod veći od prodaje (20) |
| `lib/ui/waiter/stanje_screen.dart` | upozorenje kad je upisano više nego što je bilo (23) |
| `supabase/migrations/20261208020000_ispravke_izvjestaja_3.sql` | nova migracija 15 (bugovi 11, 14) |
| `test/orders_test.dart`, `test/kasa_test.dart` | 1 novi test i 2 dopunjena |
| **Provjera svih bugova** | |
| `test/izvjestaj_test.dart` | 6 novih testova (bugovi 9, 12, 16, 20, 23) |
| `test/sync_test.dart`, `kasa_test.dart`, `orders_test.dart` | nazivi testova počinju sa „Bug N:” |
| `tool/provjeri_bugove.py` | pokrene testove bugova i ispiše tabelu 1–23 |
| `supabase/testovi/test_ispravke_izvjestaja.sql` | test servera za DEV (sve poništi na kraju) |

PDF ovog fajla: `python tool/md_u_pdf.py POPRAVKE_nacin-rada.md` (treba Chrome).
