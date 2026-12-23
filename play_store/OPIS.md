# Šanko na Google Playu: tekstovi za stranicu aplikacije

Kopira se u Play Console → **Rast korisnika → Prisutnost u trgovini → Glavna stranica u trgovini**
(engl. *Grow users → Store presence → Main store listing*). Jezik: bosanski (bs).

## Naziv aplikacije (najviše 30 znakova)

```
Šanko – knjiga šanka
```

## Kratki opis (najviše 80 znakova)

```
Smjene, ulaz, stanje i obračun šanka na telefonu. Gazda vidi sve u svakom trenu.
```

## Puni opis (najviše 4000 znakova)

```
Šanko je digitalna knjiga šanka za kafiće, barove i restorane. Umjesto sveske, kalkulatora i prepisivanja na kraju smjene, konobar sve vodi na telefonu, a gazda u svakom trenutku vidi obračun, manjak i stanje robe.

ZA KONOBARA I ŠANK
• Prijava kodom lokala i ličnim PIN-om
• Početak smjene preuzima stanje iz prethodne smjene
• ULAZ: roba koja je stigla, u par dodira
• RASHOD: novac potrošen iz kase, sa opisom
• STANJE: koliko je ostalo na kraju smjene; kafa i nes u gramima, točeno piće u litrima, ostalo na komad
• PREDAJA: kuhinja, gotovina i kartice; manjak ili višak se izračuna odmah
• NARUDŽBA: konobar kuca za stolom, šank odmah vidi šta treba spremiti
• Radi i bez interneta; sve se pošalje čim se veza vrati

ZA GAZDU
• Obračun po smjeni i za cijeli dan: šank, kuhinja, rashod, predano i manjak
• Zarada: prodajna minus nabavna cijena, po artiklu i ukupno
• Stanje robe i njena vrijednost po nabavnoj i prodajnoj cijeni
• Mjesečni izvještaj, izvještaj po konobaru i prosjek prometa
• Artikli, cijene i radnici na jednom mjestu; uvoz artikala iz Excela
• Izvoz obračuna u PDF i izvještaja u Excel
• Obavještenje na Telegram čim se smjena zaključi
• Zaključivanje smjene na daljinu, ako je konobar zaboravi

KAKO POČETI
Šanko radi uz pretplatu za lokal. Nakon dogovora dobijate kod lokala za radnike i pristup za gazdu. Ista aplikacija radi na telefonu i na Windows računaru.

Vaši podaci su vaši: svaki lokal vidi samo svoje podatke, PIN-ovi se čuvaju šifrovano, a nabavne cijene i zarada su vidljive samo gazdi.
```

## Šta je novo (bilješka uz izdanje 1.0.0)

```
Prvo izdanje Šanka: smjene, ulaz, rashod, stanje, predaja i narudžbe za konobare, te obračun, zarada, stanje robe i izvještaji za gazdu.
```

## Šta je novo (bilješka uz izdanje 1.1.1)

```
Bolji prikaz na telefonu: pregledniji spisak radnika, uredniji obračun i statistika, te kvadratići artikala u koje staju i duži nazivi i veća slova.
```

## Ostalo na stranici

| Polje | Vrijednost |
|---|---|
| Kategorija | Poslovanje (*Business*) |
| Oznake | Poslovanje, Produktivnost |
| E-mail za kontakt | `info@alphacode.ba` |
| Web stranica | po želji |
| Politika privatnosti | `https://fourthwave.info/sanko/privatnost.html` (vidi KONZOLA.md, korak 2) |

## Grafika (folder `play_store/grafika/`)

| Fajl | Gdje ide |
|---|---|
| `ikona_512.png` | Ikona aplikacije (512 × 512) |
| `naslovna_1024x500.png` | Naslovna grafika (*Feature graphic*) |
| `telefon_01.png` … `telefon_08.png` | Snimci ekrana telefona (1080 × 1920), ovim redom |

Slike se ponovo prave sa `python tool/play_grafika.py` (uputstvo je na vrhu skripte).
