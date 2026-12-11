# Izvještaj: ručno testiranje grane `nacin-rada`

**Datum:** 07.–08.12.2026
**Grana:** `origin/nacin-rada`, commit `7f83d43` („Za produkciju: Mire na načinu rada Kasa, bez više konobara”)
**Baza:** DEV (`jobfjsfmpjzrakkoptis`), aplikacija pokrenuta sa `--dart-define=SANKO_DB=dev` (traka „DEV BAZA”)
**Lokal:** Test kafic (kod `6Y7WW6`), način rada **Kasa**; prvo jedan konobar, zatim „Više konobara u smjeni” (šef smjene Bakir, konobar Kenan, šanker Adem)
**Uređaji:** Windows desktop (gazda, šef, šank) i Android emulator (konobar)

Automatski testovi: `flutter analyze` bez upozorenja, svih 117 testova prolazi.

---

## Sažetak

| # | Nalaz | Težina | Ručno potvrđeno |
|---|---|---|---|
| 1 | Narudžba poslije zaključenja smjene se gubi (ni pare ni stanje), i kod jednog i kod više konobara | **Visoka** | da |
| 2 | Konobar može stornirati narudžbu koju je šank već završio i poslužio | **Visoka** | da |
| 3 | Poslije preuzimanja smjene stari šef i dalje radi kao šef; njegovi novi unosi se odbijaju i gube | **Visoka** | da |
| 4 | Isti radnik na dva uređaja: stari uređaj prima unose koji se kasnije ne uračunaju | Srednja | da |
| 5 | Poslije odjave radnik ostaje prijavljen na serveru: „Već ste prijavljeni u ovoj smjeni na drugom uređaju” | Srednja | da |
| 6 | Uređaj ne vidi smjenu koju je otvorio drugi radnik („Nema otvorene smjene” + „Započni smjenu”) | Srednja | da |
| 7 | Konobar ne može poništiti „Završi moju smjenu” | Srednja | da |
| 8 | „Više konobara u smjeni” se može mijenjati usred otvorene smjene | Srednja | da |
| 9 | „Moje narudžbe” i „Moja prodaja” broje po danu, ne po smjeni | Srednja | da |
| 10 | Telefon ne vidi robu koju gazda doda tokom smjene dok se ne osvježi | Srednja | da |
| 11 | Šank ne dobije nikakvo obavještenje kad se narudžba koju sprema stornira | Niska | da |
| 12 | Storno se nudi za narudžbu iz zaključene smjene | Niska | da |
| 13 | Šank i „U toku” vuku narudžbe iz prethodnih smjena | Niska | da |
| 14 | Brojevi narudžbi kreću od 1 u ponoć: šank ima dvije „Narudžba 1” | Niska | da |
| 15 | Poruka prethodnog radnika ostaje kad se drugi prijavi na isti uređaj | Niska | da |
| 16 | Desktop: PIN i kod lokala ne rade sa tastature, „Gotovo” na šanku samo prevlačenjem | Niska | da |
| 17 | Pločica artikla nije siva odmah poslije narudžbe koja je potrošila stanje | Niska | da |
| 18 | „Dodaj na stanje”: „Sada na stanju” pokazuje početno, ne trenutno stanje | Niska | da |
| 19 | Stornirane narudžbe su pod karticom „Gotove” | Kozmetika | da |
| 20 | Negativno „Za predati” (rashod veći od šanka) pokazuje „Višak” | Kozmetika | da |
| 21 | Jedna odbijena smjena blokira slanje svih kasnijih smjena sa tog telefona | **Kritična** | da |
| 22 | Obračun: predaja ne poredi narudžbe sa prebrojanim (171 KM naručeno, 146 KM za predaju) | Srednja | da |
| 23 | Obračun: STANJE pokazuje negativan iznos bez upozorenja dok se ne dođe do predaje | Niska | da |

Prijedlog redoslijeda popravki: **21**, 1, 2, 3 prije produkcije; 4–10 i 22 prije uključivanja više
konobara kod nekog lokala; ostalo po mogućnosti.

---

## Šta radi ispravno

**Jedan konobar**
- Narudžba odmah puni STANJE na telefonu (KAFA 1, COCA COLA 2, ostalo 0; 8,50 KM).
- Ne može se naručiti više nego što ima na stanju: korpa staje na 44 SPRITE uz poruku
  „SPRITE: na stanju je još samo 44.”, a slanje kad je stanje 0 javlja „Narudžba nije poslana.
  SPRITE: nema na stanju”.
- Storno sa razlogom („Duplo poslano”) vraća robu na stanje, ne ulazi u prodaju, a gazda u obračunu
  vidi ko je, kada i zašto stornirao.
- Bez interneta: jasna poruka „Narudžba je možda već stigla na šank. Pošaljite je ponovo (neće se
  upisati dvaput)”. Ponovno slanje sa vraćenom mrežom upisuje samo jednu narudžbu.
- Gazda: obračun otvorene smjene je tačan (šank 11,00 KM, početno SPRITE 54 sa dodanih 10, storno
  izuzet, KAFA 14.972 → 14.965 g), „prodaja konobara” po artiklima, dijalog zaključenja smjene je
  popunjen iz narudžbi.
- Predaja konobara: manjak 0,50 KM se vidi prije i poslije zaključenja; „Sve je poslano na server”;
  automatska odjava poslije 60 s.
- Početno stanje nove smjene je krajnje stanje prethodne.
- Način rada se ne može promijeniti dok je smjena otvorena.

**Više konobara i šef smjene**
- Konobar se pridružuje otvorenoj smjeni, kuca narudžbe, a šef vidi listu „Konobari”.
- Šefovo STANJE uključuje narudžbe svih konobara i ne broji stornirane.
- „Šefa danas nema: otvaram kao zamjena” otvara smjenu; pri preuzimanju se rashod zamjene koji je već
  poslan (3 KM) prenosi u šefovu smjenu.
- Predaja i zaključenje smjene kod šefa su tačni (šank 3,00, rashod 3,00, za predaju 0,00 KM).
- Zaključenje upozori „Još nisu završili svoju smjenu: Kenan.” (ali ga dozvoli, vidi bug 1).
- Šank: „Preuzimam / Spremam ja / Pusti” radi, konobar vidi „Sprema Adem”, „Poništi” vraća narudžbu.
- Kod lokala se prihvata i malim slovima.

**Gazda**
- „Odjavi sa uređaja” u Radnicima: jasan dijalog („Unose koje telefon još nije poslao šalje se tek kad
  se na njemu neko ponovo prijavi”), poruka „Kenan je odjavljen.”. Telefon pri sljedećem slanju
  dobije „Niste prijavljeni. Prijavite se ponovo.”. Telefon je tada već bio na ekranu „Smjena
  zaključena” i na PIN se vratio odbrojavanjem, pa nije provjereno šta telefon uradi kad ga gazda
  odjavi usred rada.
- Statistika konobara (Radnici → Statistika) se slaže sa narudžbama: Kenan za decembar 56,50 KM,
  20 artikala u 9 narudžbi (COCA COLA 10, KAFA 5, MINERALNA VODA 2, SPRITE 2, CAJ 1), 3 storna,
  manjak 0,50 KM u 4. smjeni, a 3. smjena „bez predaje” jer ju je zaključio gazda.
  Razlika koju sam primijetio: statistika broji i narudžbu poslanu poslije zaključenja smjene
  (SPRITE u 00:05, bug 1; 08.12. ima 6,00 KM), koju obračun ne broji, pa se statistika i obračun za
  taj dan ne slažu.

---

## Bugovi

### 21. Jedna odbijena smjena blokira slanje svih kasnijih smjena — KRITIČNA

(Broj 21 jer je nađen zadnji; po težini je prvi.)

**Koraci**
1. Na Kenanovom telefonu ostane smjena koju server trajno odbija. Ovdje je to Smjena 6, poslije
   preuzimanja od šefa (bug 3), sa porukom „Smjena ne postoji ili nije vaša”.
2. Kenan na istom telefonu otvori novu smjenu (Smjena 2, 08.12., način Obračun), prebroji stanje,
   preda 146,00 KM i zaključi smjenu. Telefon pokaže „Smjena zaključena”.

**Stvarno:** Smjena 2 nikad ne stigne na server. U lokalnoj bazi ostaje `dirty = 6`, a gazda u
Obračunu vidi „Smjena 2 (Kenan) · u toku” sa šankom 0,00 KM, bez stanja i bez predaje. Telefon pokazuje
samo staru crvenu poruku „Server je odbio slanje: Smjena ne postoji ili nije vaša”, pa niko ne zna
da nova smjena nije poslana. Po kodu isto važi za svaku sljedeću smjenu sa tog telefona (ručno
provjereno za jednu).

**Uzrok:** `WaiterSync.pushNow()` (`lib/sync/waiter_sync.dart`, red ~568) šalje neposlane smjene u
petlji, a `SankoException` hvata *izvan* petlje, pa prva odbijena smjena prekine slanje svih ostalih.
`Repository.dirtyShifts()` nema `ORDER BY`. SQLite tada u praksi vraća redove redom upisa, pa stara
smjena dođe prva.

**Prijedlog**
- `try/catch` za svaku smjenu posebno: odbijena smjena ne smije zaustaviti ostale.
- Smjenu koju server trajno odbija (42501, „ne postoji ili nije vaša”) označiti kao odbijenu i ne
  slati je više. Radniku pokazati šta nije poslano, a gazdi prijaviti ili je ponuditi za ispravku
  obračuna.
- Poruka o grešci neka kaže na koju se smjenu odnosi („Smjena 6 od 07.12. nije primljena”).

**Napomena za druge grane:** ista petlja postoji i na `main`, i na `sanko-kasa-verzija`.
`sanko-kasa-verzija` ima i isto preuzimanje smjene (`takeOverShift`, `releaseIfTakenOver`), pa i
isti okidač kao ovdje. Na `main` i u a963945 preuzimanja nema, pa je okidač rjeđi. Ipak, bilo koja
trajna greška servera za jednu smjenu (osim konflikta, koji se rješava posebno) i tamo blokira sve
ostale smjene radnika na tom telefonu.

**Kako se popravlja telefon koji je već u tom stanju:** koliko vidim u kodu, samo brisanjem podataka
aplikacije (lokalne baze), a pri tome se gubi i neposlana smjena. Kenanov emulator je ostavljen u tom
stanju, za provjeru popravke.

---

### 1. Narudžba poslije zaključenja smjene se gubi — VISOKA

**Jedan konobar**
1. Konobar ima otvorenu smjenu na telefonu (Smjena 3).
2. Gazda na desktopu u Obračunu klikne „Zaključi smjenu”.
3. Konobar, ne znajući to, pošalje narudžbu 2× COCA COLA (6,00 KM).
4. Konobar otvori novu smjenu (Smjena 4).

**Stvarno:** narudžba je primljena (Narudžba 6, „Čeka na šanku”), ali nije ni u Smjeni 3 (zaključena
prije narudžbe) ni u Smjeni 4 (otvorena poslije). Prodano za COCA COLA u Smjeni 4 je 0. Pare
(6,00 KM) i roba (2 kom) nestaju iz obračuna i stanja.

**Više konobara (potvrđeno 08.12. u 00:05)**
1. Šef Bakir (desktop) zaključi Smjenu 6, uz upozorenje „Još nisu završili svoju smjenu: Kenan.”
2. Kenanov telefon i dalje pokazuje otvorenu smjenu (telefon je u stanju iz buga 3); Kenan pošalje
   1× SPRITE. Server narudžbu prima bez obzira na stanje telefona, jer ne provjerava ima li otvorene
   smjene.
3. Narudžba je primljena: „Moje narudžbe → U toku”: Narudžba 2 · 00:05, SPRITE, 3,00 KM,
   „Čeka na šanku”, sa dugmetom „Storniraj”. Smjena 6 je već zaključena sa šankom 3,00 KM, pa je
   ova narudžba izvan svake smjene.

**Očekivano:** server odbije narudžbu („Smjena je zaključena, započnite novu”) ili je uračuna u
sljedeću smjenu.

**Uzrok:** `place_order` u `supabase/migrations/20261204000000_nacin_rada.sql` provjerava stanje samo
`if found` (ima otvorena smjena); kad smjene nema, narudžba prolazi bez provjere. Prodano se računa po
vremenu narudžbe između `opened_at` i `closed_at` smjene, pa narudžba između dvije smjene ne pripada
nijednoj.

**Prijedlog:** u načinu rada `kasa` server odbije narudžbu kad nema otvorene smjene (posebna greška,
npr. `SK021`), a telefon na tu grešku pusti lokalnu smjenu i pokaže „Smjena je zaključena. Započnite
novu.” Kod više konobara šef ne bi trebao moći zaključiti dok neki konobar nije završio, ili bi
zaključenje trebalo automatski završiti i odjaviti sve konobare.

**Napomena za produkciju (Mire):** po kodu se isto dešava i u Ademovoj kasa verziji (a963945) na
produkciji: prodano iz narudžbi broji samo narudžbe između `opened_at` i `closed_at` smjene. Ako gazda
kod Mira zaključuje smjenu sa računara dok konobar još kuca, narudžbe u tom razmaku se ne broje. Na
produkciji ovo nije ručno provjereno.

---

### 2. Storno narudžbe koju je šank već završio — VISOKA

**Koraci**
1. Konobar pošalje narudžbu (Narudžba 9).
2. Šank je preuzme i označi „Gotovo” (piće je posluženo).
3. Konobar u „Moje narudžbe” stornira tu narudžbu.

**Stvarno:** storno prolazi. Roba se vraća na stanje, a iznos nestaje iz prodaje, iako je piće
posluženo i naplaćeno. Konobar tako može naplatiti piće i zadržati pare, a stanje i obračun se slažu.

**Uzrok:** `cancel_order` (`20261202010000_storno.sql`) ne provjerava `done_at`.

**Prijedlog:** kad je narudžba „Gotovo”, storno može uraditi samo šef ili gazda, ili ga šank mora
odobriti. Gazda u obračunu treba vidjeti oznaku „stornirano poslije posluživanja”.

---

### 3. Poslije preuzimanja smjene stari šef i dalje radi kao šef — VISOKA

**Koraci**
1. Kenan otvori smjenu kao zamjena („Šefa danas nema”) i unese rashod 3 KM (poslan).
2. Bakir, pravi šef, preuzme smjenu. Rashod od 3 KM se ispravno prenese.
3. Kenanov telefon i dalje pokazuje šefov ekran (Obračun sa Stanje, Ulaz robe i Rashod; Konobari).
4. Kenan unese novi rashod 2 KM.

**Stvarno:** telefon prihvati unos, a slanje padne sa tehničkom porukom „Server je odbio slanje:
Smjena ne postoji ili nije vaša”. Rashod od 2 KM se nigdje ne uračuna. Kenan nije prebačen u
konobara niti odjavljen.

**Šta se dalje dešava sa tim telefonom (potvrđeno 08.12.)**
- Bakir zaključi smjenu, a Kenanov telefon i dalje pokazuje „Smjena 6 · od 23:59” sa šefovim
  menijima, i poslije ⟳ i poslije ponovne prijave.
- Kenan na telefonu može „zaključiti” tu smjenu, sa brojkama drugačijim od servera: za predaju
  −2,00 KM i rashod 5,00 KM, a na serveru 0,00 KM i 3,00 KM. Dijalog pri tome navodi samog Kenana
  pod „Još nisu završili svoju smjenu: Kenan”.
- Smjena 6 zauvijek ostaje u lokalnoj bazi telefona kao neposlana (`shifts.dirty = 2`), zajedno sa
  rashodom „Limun” 2 KM. Server je nikad neće primiti.
- Zbog toga i sljedeća, ispravna smjena na tom telefonu (Smjena 1, 08.12.) pokazuje crvenu grešku
  „Server je odbio slanje: Smjena ne postoji ili nije vaša”.
- Svaka odjava sa tog telefona preskače odjavu na serveru, a to je uzrok buga 5.

**Uzrok:** `releaseIfTakenOver` (`lib/sync/waiter_sync.dart`) se poziva samo iz
`_ChiefHomeState.initState` (`lib/ui/waiter/worker_home.dart`), tj. samo kad se šefov početni ekran
ponovo otvori, i to samo dok je preuzeta smjena još otvorena (`venue.shiftId == local.id`). Telefon
koji je na tom ekranu u trenutku preuzimanja ništa ne primijeti. Kad novi šef zaključi smjenu, uslov
više nikad nije ispunjen, pa telefon smjenu nikad ne pusti, ni poslije ⟳ ni poslije ponovne prijave.
Greška `42501` pri slanju unosa se ne koristi kao znak preuzimanja.

**Prijedlog:** na tu grešku telefon odmah pusti lokalnu smjenu, prebaci radnika u konobara i pokaže
„Smjenu je preuzeo Bakir. Rashod od 2 KM nije uračunat, javite šefu.” Još bolje: telefon zamjene
provjerava preuzimanje prije svakog unosa.

---

### 4. Isti radnik na dva uređaja — SREDNJA

**Koraci:** Kenan ima otvorenu Smjenu 5 na telefonu, pa se prijavi na računaru i smjena se nastavi
tamo. Na starom telefonu zatim unese rashod 5 KM.

**Stvarno:** stari telefon ništa ne primijeti i prima unos bez upozorenja, a tek poslije slanja javi
da je smjena nastavljena na drugom uređaju i da unosi „nisu uračunati”. Rashod od 5 KM je izgubljen.

**Prijedlog:** kad se radnik prijavi na novom uređaju, stari uređaj pri sljedećem kontaktu sa serverom
odmah odjaviti (prije unosa), sa porukom „Prijavljeni ste na drugom uređaju”. Unose koji nisu poslani
pokazati prije odjave.

---

### 5. Poslije odjave radnik ostaje prijavljen na serveru — SREDNJA

**Prvi put:** Kenan, šef Smjene 5, odjavio se i sa emulatora i sa računara, pa se pokušao ponovo
prijaviti. Dobio je „Već ste prijavljeni u ovoj smjeni na drugom uređaju” i nije mogao raditi dok se
nije prijavio na uređaju sa kojeg je ostala stara prijava. Uzrok tada nije utvrđen.

**Ponovljeno sa poznatim uzrokom (08.12.)**
1. Na Kenanovom telefonu je ostala neposlana Smjena 6 (vidi bug 3).
2. Kenan otvori novu smjenu na tom telefonu, pa se odjavi. Odjava prođe bez ikakvog upozorenja.
3. Kenan se pokuša prijaviti na računaru („Konobar i šank”).

**Stvarno:** „Već ste prijavljeni u ovoj smjeni na drugom uređaju”.

**Uzrok:** `WaiterSync.logout()` (`lib/sync/waiter_sync.dart`, oko reda 313) izlazi bez
`_backend.logout()` kad `_repo.hasUnsent()` vrati true. Neposlana smjena koju server odbija ostaje
zauvijek, pa svaka odjava sa tog telefona ostavlja prijavu u `private.worker_sessions`, a okidač
`worker_sessions_before_insert_single` blokira prijavu na drugom uređaju. Korisnik nigdje ne vidi da
odjava nije prošla.

**Šta pomaže:** gazdino „Odjavi sa uređaja” u Radnicima radi (vidi „Šta radi ispravno”).

**Prijedlog**
- Odjava uvijek pokuša obrisati prijavu na serveru. Ako ima neposlanih unosa, prvo upozori
  („Rashod 2 KM nije poslan. Odjaviti se ipak?”).
- Unos koji server trajno odbija (`42501`, smjena ne postoji) ne smije ostati „neposlan” zauvijek:
  pokazati ga radniku i gazdi, pa ga skloniti iz reda za slanje.
- Poruka „Već ste prijavljeni” neka kaže šta da radnik uradi („Zamolite gazdu da vas odjavi sa
  uređaja u Radnicima”).

---

### 6. Uređaj ne vidi smjenu koju je otvorio drugi radnik — SREDNJA

**Koraci**
1. Bakir (pravi šef) je prijavljen na računaru i vidi „Nema otvorene smjene”.
2. Kenan na telefonu otvori smjenu kao zamjena (Smjena 6, 23:59).

**Stvarno**
- Bakir i dalje vidi „Nema otvorene smjene” i dugme „Započni smjenu”; ni ⟳ ne pomaže.
- „Započni smjenu” javi „Smjenu još nije zaključio/la Kenan”, a ekran ostaje isti, bez dugmeta za
  ulazak ili preuzimanje. Bakir je zaglavljen dok se ne odjavi i ponovo prijavi.
- Da bi preuzeo smjenu, mora se prvo pridružiti kao konobar.
- Isti zbunjujući ekran („Nema otvorene smjene” + „Započni smjenu”) vidjeli su ranije i Bakir i Kenan
  na računaru dok je smjena bila otvorena.

**Uzrok:** `KasaGate._waiting` ne osvježava smjenu za radnike koji mogu voditi smjenu (`canLead`) kad
nema otvorene, a ⟳ ne učitava ponovo `venue_shift`.

**Prijedlog:** ⟳ i povremeno osvježavanje uvijek učitaju `venue_shift`. Kad je smjena otvorena, šef
odmah vidi „Smjenu vodi Kenan (zamjena) — Preuzmi smjenu”, a konobar „Pridruži se smjeni”.

---

### 7. Konobar ne može poništiti „Završi moju smjenu” — SREDNJA

Konobar koji greškom klikne „Završi moju smjenu” više ne može kucati do kraja smjene, ni na istom ni
na drugom uređaju (Bakir, provjereno na 2 uređaja). `join_shift` ne briše `finished_at`. Prijedlog: ponovno
pridruživanje briše `finished_at`, ili šef može vratiti konobara.

### 8. „Više konobara u smjeni” se može mijenjati usred smjene — SREDNJA

Način rada (Obračun/Kasa) se ispravno ne može promijeniti dok je smjena otvorena, ali prekidač „Više
konobara u smjeni” može: uključen je usred otvorene smjene, bez upozorenja (`vendor_set_kasa_mode`
nema provjeru otvorene smjene). Šta se dešava sa telefonima koji su tada u smjeni, posebno kad se
prekidač isključi, nije provjereno. Prijedlog: ista provjera kao kod `vendor_set_work_mode`.

### 9. „Moje narudžbe” i „Moja prodaja” broje po danu, ne po smjeni — SREDNJA

**Koraci:** isti konobar je imao Smjenu 1 (15:04–15:23) i Smjenu 3 (od 22:44), isti dan.

**Stvarno**
- Početni ekran: „Prodano u smjeni 8,50 KM”, „Čeka na šanku 1 narudžba”.
- „Moje narudžbe → U toku (2)”: i Narudžba 1 iz Smjene 1 (15:23).
- „Moja prodaja”: **20,00 KM** (COCA COLA 5, KAFA 2) = 11,50 iz Smjene 1 + 8,50 iz Smjene 3.

**Uzrok:** `waiter_orders(p_token, p_mine => true)` (`20261202010000_storno.sql`) filtrira
`business_date = danas`. Ekran „Moja prodaja” zato miješa smjene istog dana, a smjena koja pređe
ponoć gubi narudžbe prije ponoći.

**Prijedlog:** „Moje narudžbe” i „Moja prodaja” za otvorenu smjenu neka koriste `my_shift_orders`
(već postoji i radi po smjeni, koristi ga početni ekran), a bez smjene danas kao do sada.

### 10. Telefon ne vidi robu koju gazda doda tokom smjene — SREDNJA

**Koraci**
1. Otvorena smjena, SPRITE 44 na stanju.
2. Gazda u Artiklima → „Dodaj na stanje” → SPRITE +10 („Dodano 10 kom na stanje: SPRITE”).
3. Konobar u Narudžbi tapne SPRITE 55 puta.

**Stvarno:** korpa staje na 44 („na stanju je još samo 44”), iako server ima 54. Tek poslije ⟳ na
ekranu Narudžba pušta 54.

**Uzrok:** `WaiterSync.portionsLeft()` za telefon koji vodi smjenu računa iz lokalnog početnog stanja,
koje se mijenja tek kad se smjena osvježi sa servera.

**Prijedlog:** prije provjere stanja osvježiti otvorenu smjenu (`importShift`) ili u kasa načinu
uvijek uzeti `waiter_stock` sa servera. Na serveru je provjera ionako tačna. *(Ova provjera potiče iz
kasa grane a963945.)*

---

### 11. Šank ne zna da je narudžba stornirana — NISKA

Šanker Adem je imao „Spremam ja” na Narudžbi 8. Kad ju je konobar stornirao, kartica sa šanka je
samo nestala, bez poruke, pa šanker može nastaviti spremati piće. Prijedlog: kratko obavještenje
„Narudžba 8 stornirana: <razlog>”.

### 12. Storno se nudi za narudžbu iz zaključene smjene — NISKA

Narudžba 1 (15:23, Smjena 1) u „U toku” ima dugme „Storniraj”. Server ispravno odbija: „Smjena te
narudžbe je zaključena. Storno sada može uraditi samo gazda ispravkom obračuna.” Bolje je da se dugme
ne prikazuje za narudžbe prije početka trenutne smjene.

### 13. Šank i „U toku” vuku narudžbe iz prethodnih smjena — NISKA

Šank prikazuje sve nezavršene narudžbe zadnja 24 sata (`created_at > now() - 1 day`), pa narudžbe iz
prethodne smjene koje niko nije označio kao gotove ostaju „Čeka na šanku” satima. Prijedlog: šank i
„U toku” samo za trenutnu smjenu, ili automatski „gotovo” pri zaključenju smjene.

### 14. Brojevi narudžbi kreću od 1 u ponoć — NISKA

Broj narudžbe se računa po `business_date`. Poslije ponoći šank je imao dvije „Narudžba 1”:
jučerašnju nezavršenu i Kenanovu novu od 00:00. Prijedlog: brojati po smjeni.

### 15. Poruka prethodnog radnika ostaje na uređaju — NISKA

Kenanova poruka („Smjena 5 nastavljena je na drugom telefonu…”) ostala je prikazana i kad se na isti
uređaj prijavio Bakir. Prijedlog:
brisati `notice` pri odjavi i pri prijavi drugog radnika.

### 16. Desktop: tastatura i miš — NISKA

- PIN tastatura ne prima brojeve sa tastature računara, samo klikove.
- Enter ne potvrđuje kod lokala.
- Na šanku se „Gotovo” označava samo prevlačenjem kartice (Dismissible), što je mišem nezgodno i
  nije očigledno. Prijedlog: i dugme „Gotovo” na kartici.

### 17. Pločica artikla nije siva odmah poslije narudžbe — NISKA

Poslije narudžbe 44 SPRITE (stanje 0) pločica SPRITE je i dalje aktivna i dodaje 1 bez upozorenja.
Slanje se ispravno blokira, a pločica posivi tek nakon toga. Prijedlog: poslije uspješnog slanja
osvježiti `_left`.

### 18. „Dodaj na stanje”: „Sada na stanju” nije trenutno stanje — NISKA

Dijalog piše „Sada na stanju: 44 kom”, a to je početno stanje smjene (bez prodanog iz narudžbi).
Prijedlog: tekst „Početno stanje smjene” ili prikaz stvarnog stanja. *(Kasa grana a963945.)*

### 19. Stornirane narudžbe su pod „Gotove” — KOZMETIKA

Jasno su označene „Stornirano” i razlogom, ali kartica se zove „Gotove (1)”.

### 20. Negativno „Za predati” — KOZMETIKA

Kad je rashod veći od prodaje (šank 3,00, rashod 5,00), predaja piše „Za predati: −2,00 KM”, a uz
predano 0,00 KM „Višak 2,00 KM vidi i gazda.” (viđeno na Kenanovom telefonu, u smjeni iz buga 3).
Novca nema više nego što treba: iz kase je za rashod uzeto 2,00 KM više nego što je prodano, pa je
„višak” pogrešna riječ. Prijedlog: „Rashod je veći od prodaje za 2,00 KM” umjesto viška.

### 22. Obračun: predaja ne poredi narudžbe sa prebrojanim — SREDNJA

U načinu Obračun Kenan je poslao narudžbe za 171,00 KM (1 CAJ i 56 SPRITE), a početni ekran pokazuje
„Prodano u smjeni 171,00 KM”. Po prebrojanom stanju za predaju je 146,00 KM. Kad preda 146,00, predaja
piše „Tačno · predano sve”, a razlika od 25 KM između narudžbi i prebrojanog se konobaru nigdje ne
pokazuje. Konobar vidi dva različita broja bez objašnjenja. Šta bi gazda vidio nije provjereno, jer
Kenanovo zaključenje zbog buga 21 nije stiglo na server.

Prijedlog: na predaji i u gazdinom obračunu prikazati „Po narudžbama 171,00 KM, po stanju 146,00 KM”
i označiti razliku.

### 23. Obračun: negativan iznos na STANJU bez upozorenja — NISKA

Kad se upiše više nego što je bilo (COCA COLA: bilo 42, upisano 50), STANJE odmah pokaže
„Uneseno 2 od 5 · −19,00 KM” i ne kaže zašto. Upozorenje „Prebrojano je više nego što je bilo…
COCA COLA (bilo 42, uneseno 50)” se pojavi tek na predaji (i u dijalogu zaključenja), a zaključenje
je dozvoljeno: na telefonu je COCA COLA „−8 × 3,00 = −24,00”, a za predaju 146,00 KM. Prijedlog:
upozoriti odmah pri unosu („Bilo je 42. Da li je stigla roba?”).

---

**Način rada Obračun (08.12.)**
- Superadmin prebacuje Kasa → Obračun i nazad Obračun → Kasa kad nema otvorene smjene. Oznaka u
  listi kafića se odmah promijeni.
- Telefon pri sljedećoj prijavi sam pokupi novi način: STANJE traži „Koliko je ostalo na kraju
  smjene”, a KAFA „prodane porcije”.
- Narudžbe u Obračunu nemaju ograničenje stanja (56 SPRITE od 54 je primljeno). To odgovara
  Obračunu, jer se roba broji na kraju.
- Predaja i dijalog zaključenja upozoravaju „Prebrojano je više nego što je bilo: COCA COLA”.
- Pošto Kenanovo zaključenje nije stiglo (bug 21), Smjenu 2 sam zaključio kao gazda i upisao isto
  stanje kao Kenan, ali sa tačnih 42 COCA COLA i gotovinom 146 KM. Gazdin obračun je tačan: šank
  170,00 KM, predano 146,00 KM, manjak 24,00 KM i „Niska zaliha: SPRITE (nema na zalihi)”.

## Rizici iz koda koji još nisu ručno potvrđeni

1. **Jedan uređaj po radniku se može zaobići.** Okidač `worker_sessions_before_insert_single` blokira
   drugu prijavu samo ako je radnik *već u smjeni*. Ako se prijavi na dva telefona prije ulaska u
   smjenu, oba ostaju prijavljena (srodno bugu 4).
2. **„Šefa danas nema: otvaram kao zamjena”** može kliknuti svaki konobar, bez odobrenja gazde.
   Gazda vidi oznaku zamjene u obračunu. Provjeriti je li to željeno ponašanje.

## Šta još nije testirano

- Obračun sa jednim konobarom (bez „Više konobara”).
- Nova lozinka gazde iz panela superadmina (namjerno nije dirano, da gazdina lozinka ostane ista).
