# Promjene baze

Skripte koje treba pokrenuti u Supabase SQL Editoru kad se baza dovodi na novu verziju
aplikacije. Pokreću se redom, svaka jednom. Nova baza od nule: sve iz `migrations/`, redom
po nazivu (vidi README).

| Datum | Skripta | Šta donosi | Obavezno |
|---|---|---|---|
| 2026-10-20 | `migrations/20261020000000_predaja_izvjestaji.sql` | predaja novca, kuhinja, izvještaji, minimalna zaliha, Telegram | da |
| 2026-10-21 | `migrations/20261021000000_narudzbe.sql` | uloge radnika (konobar, šank), stolovi, narudžbe sa stola na šank | da, prije nove aplikacije |
| 2026-11-03 | `migrations/20261022000000_kafa_grami.sql` | kafa i nes u gramima: gramaža porcije uz artikal, prodano = porcije, sa zalihe se skida porcije × gramaža; ulaz kafe u gramima | da, prije nove aplikacije |
| 2026-11-05 | `migrations/20261023000000_tudja_smjena.sql` | telefon pita server je li gazda zaključio tuđu smjenu ostalu otvorenu na telefonu, da sljedeći konobar može početi | da, prije nove aplikacije |
| 2026-11-06 | `migrations/20261024000000_ispravke_sinhronizacije.sql` | prijava ograničena i po IP adresi, telefon ne zaboravlja ispravan PIN kad je prijava zaključana; smjenu vodi jedan telefon; jasne greške kad je gazda zaključio smjenu ili dodao artikal pri zaključenju; anomalija kafe u gramima | da, prije nove aplikacije |
| 2026-11-11 | `migrations/20261025000000_narudzbe_izbor.sql` | izbor uz stavku narudžbe (kafa: dužina i mlijeko; čaj: vrsta) | da, prije nove aplikacije |
| 2026-11-23 | `migrations/20261126000000_nabavna_cijena.sql` | nabavna cijena artikla (kafa po 1 kg) i zarada u obračunu i izvještaju; telefon je ne vidi | da, prije nove aplikacije |
| 2026-11-29 | `migrations/20261129000000_toceno_ml.sql` | točeno piće u mililitrima: porcija (npr. 0,03 l), flaša ili bure za ulaz na flaše, nabavna cijena po 1 l; računa se kao kafa u gramima | da, prije nove aplikacije |
| 2026-11-29 | `migrations/20261129010000_nabavna_stare_smjene.sql` | nabavna cijena upisana naknadno dopuni i zaključene smjene koje je nisu imale, pa obračun, izvještaj i prosjek pokažu zaradu i za ranije dane | da, bilo kad |
| 2026-11-30 | `migrations/20261130000000_prodano_iz_narudzbi.sql` | prodano iz narudžbi: telefon povuče koliko je čega naručeno od početka smjene (sa svih telefona) i to upiše kao prodano; konobar na kraju smjene samo pregleda | da, prije nove aplikacije; bez nje STANJE javlja da narudžbe nisu učitane i prodano se kuca ručno |
| 2026-11-30 | `migrations/20261130010000_dodaj_na_stanje.sql` | gazda u Artiklima dodaje robu na stanje i za artikal koji još nema zaključenu smjenu (npr. dodan usred smjene ili poslije brisanja obračuna) | da; bez nje Dodaj na stanje za takav artikal javlja da funkcija ne postoji |
| 2026-12-02 | `migrations/20261202000000_preuzimam.sql` | više šankera: dugme „Preuzimam”, ostali vide ko sprema narudžbu; samo dodaje kolone i funkciju `claim_order`, stara aplikacija radi kao prije | da, prije nove aplikacije; prvo na DEV |
| 2026-12-02 | `migrations/20261202010000_storno.sql` | storno narudžbe sa razlogom (konobar, smjena u toku); šank i prodano iz narudžbi preskaču stornirane, gazda ih vidi u obračunu; stara aplikacija nikad ne stornira, pa za nju ostaje isto | da, poslije preuzimam.sql; prvo na DEV |
| 2026-12-02 | `migrations/20261202020000_vise_konobara.sql` | kasa način lokala (`venues.kasa_mode`, zadano isključen): više konobara u smjeni šefa sa ličnom predajom, provjera stanja na serveru pri narudžbi; lokal bez kasa načina radi kao prije | da, poslije storno.sql; prvo na DEV |
| 2026-12-02 | `migrations/20261202030000_sef_smjene.sql` | kasa način: gazda označi šefove smjene (`workers.can_lead`), samo šef otvara smjenu, pravi šef je može preuzeti; konobari bez brojanja para samo završe svoju smjenu; kuca samo ko je u smjeni | da, poslije vise_konobara.sql; prvo na DEV |
| 2026-12-03 | `migrations/20261203000000_uredjaj_i_prodaja_konobara.sql` | kasa način: radnik u otvorenoj smjeni prijavljen samo na jednom uređaju (okidač na prijavi), `waiter_logout`, gazda `admin_worker_logout`; `venue_shift` javlja ima li šankera; prodaja po konobaru i artiklu u `admin_shift_workers` | da, poslije sef_smjene.sql; prvo na DEV |
| 2026-12-03 | `migrations/20261203010000_prodaja_konobara_svi_lokali.sql` | `admin_shift_workers` vraća i smjene lokala sa jednim konobarom kad su kucane narudžbe | da, poslije uredjaj_i_prodaja_konobara.sql; prvo na DEV |
| 2026-12-03 | `migrations/20261203020000_statistika_konobara.sql` | nova funkcija `admin_worker_stats`: statistika jednog konobara za gazdu | da, nova funkcija; prvo na DEV |
| 2026-12-04 | `migrations/20261204000000_nacin_rada.sql` | `venues.work_mode` (obracun zadano / kasa); provjera stanja pri narudžbi i `waiter_stock` po načinu rada umjesto po `kasa_mode`; `venue_shift` javlja `work_mode`; superadmin `vendor_work_modes`, `vendor_set_work_mode` | da, poslije statistika_konobara.sql; za Mire (obracun, bez kasa_mode) place_order radi isto; prvo na DEV |
| 2026-12-08 | `migrations/20261208000000_ispravke_izvjestaja.sql` | ispravke iz izvještaja 07.12.: `place_order` u načinu kasa odbija narudžbu bez otvorene smjene (SK021, bug 1); `cancel_order` poslije „Gotovo” pušta samo šefa smjene, a šef smije stornirati i tuđu narudžbu svoje smjene (bug 2) | da, poslije nacin_rada.sql; mijenja rad Mira (kasa): narudžba poslije zaključenja javlja grešku; prvo na DEV i test sa a963945 |
| 2026-12-08 | `migrations/20261208010000_ispravke_izvjestaja_2.sql` | ispravke iz izvještaja 07.12., drugi dio: nova `shift_on_this_device` (telefon pušta smjenu koju je isti radnik nastavio na drugom uređaju, bug 4); `join_shift` vraća konobara koji je završio svoju smjenu (bug 7); `vendor_set_kasa_mode` odbija promjenu dok je smjena otvorena (bug 8) | da, poslije ispravke_izvjestaja.sql; za Mire ništa se ne mijenja; bez nje nova aplikacija radi, samo bez tih provjera |
| 2026-12-08 | `migrations/20261208020000_ispravke_izvjestaja_3.sql` | ispravke iz izvještaja 07.12., treći dio: `place_order` narudžbi u otvorenoj smjeni daje dan smjene (brojevi ne kreću od 1 u ponoć, bug 14); `waiter_orders` za „Moje” vraća narudžbe od početka otvorene smjene; nova `bar_cancelled` (šank javlja storno, bug 11) | da, poslije ispravke_izvjestaja_2.sql; za Mire: brojevi i „Moje narudžbe” po smjeni preko ponoći; prvo na DEV i test sa a963945 |
| 2026-12-09 | `migrations/20261209000000_kuhinja.sql` | grana kuhinja: vrste artikla `jelo` i `namirnica`, jedinica `kom`, tabela `recipe_lines` (normativ), `venues.kitchen_mode` + `vendor_kitchen_modes`/`vendor_set_kitchen_mode`; jelo ne ulazi u stavke smjene; `sync_shift` i `admin_close_shift` računaju ostatak namirnica po normativu (`private.fill_ingredients`) i, sa kuhinjom, iznos kuhinje iz kucanih jela (`private.kitchen_amount`); `waiter_menu` bez namirnica, jela samo sa kuhinjom; `admin_current_stock` i za namirnice | da, poslije ispravke_izvjestaja_3.sql; lokal bez kuhinje (Mire) radi kao prije; kuhinja se uključuje tek kad su svi uređaji lokala na novoj verziji |
| 2026-10-21 | `obrisi_sve_podatke.sql` | briše sve osim superadmina; dopunjena za Telegram tabele | samo za test od nule |

Bez `20261021000000_narudzbe.sql` aplikacija radi, ali NARUDŽBA na telefonu javlja grešku,
a gazda ne može birati ulogu radnika ni unositi stolove.

Poslije `20261022000000_kafa_grami.sql` gazda u Artiklima za kafu i nes upisuje zalihu u
gramima i gramažu jedne porcije (npr. 20 g). Stare probne smjene vođene po brojaču aparata
tada daju pogrešno utrošeno; za test od nule ih obrišite sa `obrisi_sve_podatke.sql`.
