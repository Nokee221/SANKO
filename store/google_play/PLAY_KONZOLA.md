# Google Play: šta se upisuje u Play Console

Redom kako ide u Play Consoleu. Sve slike su u ovom folderu.

## 1. Napravi aplikaciju (Create app)
- **App name:** Šanko – knjiga šanka
- **Default language:** Bosanski (bs) – ako ga nema u listi, Hrvatski (hr-HR)
- **App or game:** App
- **Free or paid:** Free (pretplata se plaća van Playa, ugovorom sa lokalom)

## 2. Main store listing
**Kratki opis (do 80 znakova):**
> Digitalna knjiga šanka: smjene, narudžbe, stanje robe i obračun za kafiće.

**Puni opis:**
> Šanko je digitalna knjiga šanka za kafiće, barove i restorane. Zamjenjuje svesku na šanku i papirne obračune.
>
> ZA KONOBARE I ŠANK
> • Prijava kodom lokala i ličnim PIN-om
> • Narudžbe po stolovima u par dodira, šank ih odmah vidi
> • Ulaz robe, rashod i brojanje stanja na kraju smjene
> • Predaja smjene sa jasnim iznosom za predaju
>
> ZA GAZDU
> • Obračun po smjeni i za cijeli dan, sa manjkom ili viškom
> • Stanje robe i vrijednost robe na lageru
> • Izvještaji o prometu, prosjek potrošnje i upozorenje na nisku zalihu
> • Upravljanje artiklima, cijenama i radnicima
> • Izvoz u PDF i Excel
>
> Radi na telefonu, tabletu i računaru. Podaci se šalju na server šifrovano i svaki lokal vidi samo svoje podatke.
>
> Šanko je namijenjen lokalima sa pretplatom. Za pristup nas kontaktirajte.

**Grafika:**
- App icon: `ikonica_512.png`
- Feature graphic: `feature_graphic_1024x500.png`
- Phone screenshots: svih 8 iz `screenshots/` (1080×1920)
- Tablet screenshots: nisu obavezni; preskoči ili dodaj iste

**Kategorija:** Business (Poslovanje). **Kontakt e-mail:** tvoj e-mail za podršku.

## 3. App content (Policy)
- **Privacy policy:** URL na kojem je objavljen `docs/privatnost.html` (prije toga popuni `[NAZIV FIRME…]` i `[KONTAKT E-MAIL]` u fajlu).
- **App access:** *All or some functionality is restricted* → upiši probni nalog:
  - Gazda: e-mail i lozinka probnog lokala
  - Konobar: kod lokala i PIN
  - Uputa: „Na prvom ekranu izaberite Gazda za e-mail prijavu ili Konobar/Šank za kod lokala i PIN.”
- **Ads:** No, my app does not contain ads.
- **Content rating:** upitnik → kategorija *Utility, Productivity, Communication or Other*; na sva pitanja o nasilju, kocki, drogama itd. odgovor *No*. (Alkohol se samo prodaje u lokalu, aplikacija ga ne promoviše: *No*.)
- **Target audience:** 18 i više.
- **News app:** No. **COVID-19 app:** No. **Government app:** No. **Financial features:** *My app doesn't provide any financial features* (to je knjigovodstvo lokala, ne plaćanje).
- **Data safety:**
  - Does your app collect or share user data? **Yes** (collect), share: **No**
  - Is all data encrypted in transit? **Yes**
  - Can users request data deletion? **Yes** (preko e-maila iz politike privatnosti)
  - Prikupljeni podaci:
    | Kategorija | Tip | Svrha | Obavezno |
    |---|---|---|---|
    | Personal info | Email address (gazda) | App functionality, Account management | Da |
    | Personal info | Name (ime radnika) | App functionality | Da |
    | Personal info | User IDs (oznaka radnika/naloga) | App functionality, Account management | Da |
    | Financial info | Purchase history / Other financial info (promet, predaja, cijene lokala) | App functionality | Da |
    | Device or other IDs | Device ID (slučajna oznaka uređaja) | App functionality, Fraud prevention/security | Da |
  - Ništa se ne koristi za reklame ni analitiku.

## 4. Testiranje i izdanje
- Ako je nalog lični i napravljen poslije novembra 2023: prvo **Closed testing** sa najmanje 12 testera 14 dana, tek onda **Production**.
- Ako je nalog firmin ili stari lični: može odmah *Production*, ali je preporuka prvo *Internal testing* (do 100 testera, bez pregleda).
- Upload: `build/app/outputs/bundle/release/app-release.aab`.
- Release notes (bs): „Prvo izdanje Šanka na Google Playu.”
