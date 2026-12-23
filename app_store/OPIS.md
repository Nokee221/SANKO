# Šanko na App Storeu: tekstovi za stranicu aplikacije

Kopira se u App Store Connect → aplikacija → **Distribution** → verzija za iOS (naziv, podnaslov,
opis, ključne riječi) i **App Information** (kategorija, politika privatnosti).

**Jezik:** App Store ne nudi bosanski. Primarni jezik stranice je **hrvatski (Croatian)**, a
tekstovi ostaju ovakvi. Iste tekstove u BiH vide svi kojima je iPhone na bosanskom, srpskom ili
hrvatskom.

Granice znakova su Appleove. Tekstovi ispod su ispod tih granica (provjereno skriptom; ključne
riječi i u bajtovima, jer se slova sa kvačicama mogu računati duplo).

## Naziv aplikacije (najviše 30 znakova)

```
Šanko – knjiga šanka
```

## Podnaslov / Subtitle (najviše 30 znakova)

```
Smjene, stanje i obračun šanka
```

## Promotivni tekst / Promotional Text (najviše 170 znakova)

Može se mijenjati bilo kad, bez novog izdanja i bez pregleda.

```
Konobar vodi smjenu na telefonu, a gazda u svakom trenutku vidi obračun, manjak i stanje robe. Radi i bez interneta.
```

## Opis / Description (najviše 4000 znakova)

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
Šanko koriste lokali koji imaju ugovor sa firmom Alpha Code d.o.o. Kod lokala za radnike i pristup za gazdu dobijate od nas. Isti podaci se vide i na računaru u lokalu.

Vaši podaci su vaši: svaki lokal vidi samo svoje podatke, PIN-ovi se čuvaju šifrovano, a nabavne cijene i zarada su vidljive samo gazdi.
```

Razlike u odnosu na Google Play:
- **„KAKO POČETI”:** nema riječi „pretplata” ni „Windows”. Apple ne voli da opis upućuje na
  plaćanje van aplikacije, niti da spominje druge platforme. Pretplata se plaća van
  aplikacije, a to Apple dozvoljava za usluge koje firma prodaje lokalima za njihove radnike
  (pravilo 3.1.3(c)). Recenzentu je to objašnjeno u napomeni (vidi `KONZOLA.md`).

## Ključne riječi / Keywords (najviše 100 znakova)

Odvajaju se zarezom, bez razmaka. Riječi iz naziva i podnaslova (šanko, knjiga, šank, smjene,
stanje, obračun) se ne ponavljaju, jer ih Apple već pretražuje.

```
kafić,bar,restoran,konobar,kasa,inventura,ugostiteljstvo,promet,manjak,predaja,gazda,narudžba
```

## Šta je novo / What's New

Za prvo izdanje se ne popunjava. Za sljedeća izdanja, npr.:

```
Ispravke i poboljšanja.
```

## Ostalo

| Polje | Vrijednost |
|---|---|
| Primarna kategorija | Business (Poslovanje) |
| Sekundarna kategorija | Productivity (Produktivnost), po želji |
| Politika privatnosti (*Privacy Policy URL*) | `https://fourthwave.info/sanko/privatnost.html` |
| Podrška (*Support URL*) | `https://fourthwave.info/sanko/` (ima dio Kontakt: telefon i WhatsApp) |
| Marketinški link (*Marketing URL*) | ne treba, isti je kao link za podršku |
| Autorska prava (*Copyright*) | `2026 Alpha Code d.o.o.` |
| Cijena | Besplatno (Free) |
| Verzija | `1.1.1`, isto kao u `pubspec.yaml` |

## Slike (folder `app_store/grafika/`)

| Fajl | Gdje ide |
|---|---|
| `iphone_01.png` … `iphone_08.png` | iPhone 6.9" ili 6.3" (1206 × 2622), ovim redom |

Apple iz ovih slika sam pravi slike za manje iPhone ekrane. Za iPad ne trebaju, jer je
aplikacija samo za iPhone. Ikona se ne učitava posebno, ide uz verziju iz Xcodea.

Slike se ponovo prave ovako. Prvo snimci iz testova:

```bash
SANKO_SHOTS=1 SANKO_SCALE=3 flutter test test/flow_test.dart test/orders_test.dart test/mobile_admin_test.dart --update-goldens
```

Zatim slike od snimaka:

```bash
python tool/app_store_grafika.py
```
