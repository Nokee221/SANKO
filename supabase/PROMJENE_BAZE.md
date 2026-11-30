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
| 2026-10-21 | `obrisi_sve_podatke.sql` | briše sve osim superadmina; dopunjena za Telegram tabele | samo za test od nule |

Bez `20261021000000_narudzbe.sql` aplikacija radi, ali NARUDŽBA na telefonu javlja grešku,
a gazda ne može birati ulogu radnika ni unositi stolove.

Poslije `20261022000000_kafa_grami.sql` gazda u Artiklima za kafu i nes upisuje zalihu u
gramima i gramažu jedne porcije (npr. 20 g). Stare probne smjene vođene po brojaču aparata
tada daju pogrešno utrošeno; za test od nule ih obrišite sa `obrisi_sve_podatke.sql`.
