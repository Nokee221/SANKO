# Šanko na App Storeu: App Store Connect korak po korak

Redoslijed: nalog firme → aplikacija u App Store Connectu → podaci o aplikaciji → demo lokal →
verzija iz Xcodea u TestFlight → stranica verzije → pregled.
Tekstovi za stranicu su u `OPIS.md`, a slike u `grafika/`. Tehnički dio (Xcode, potpis) je u
`docs/OBJAVA_PRODAVNICE.md`.

Nazivi polja su na engleskom, kako ih App Store Connect prikazuje. Apple ih ponekad
preimenuje, pa se mogu malo razlikovati.

## 1. Nalog firme (radi Kenan)

- Apple Developer Program kao firma (D-U-N-S broj Alpha Code d.o.o.), 99 USD godišnje.
- U Xcodeu: **Settings → Accounts** → dodati Apple ID naloga firme.

## 2. Nova aplikacija

**App Store Connect → Apps → + → New App**

| Polje | Vrijednost |
|---|---|
| Platforms | iOS |
| Name | `Šanko – knjiga šanka` |
| Primary Language | **Croatian** (bosanskog nema) |
| Bundle ID | `com.alphacodesolutions.sanko` (prvo ga registrovati u Certificates, Identifiers & Profiles, ili ga Xcode sam napravi pri prvom potpisivanju) |
| SKU | `sanko` (interna oznaka, ne vidi se nigdje) |
| User Access | Full Access |

## 3. App Information

| Polje | Vrijednost |
|---|---|
| Subtitle | iz `OPIS.md` |
| Category | Primary: **Business**, Secondary: Productivity (po želji) |
| Content Rights | **No**: aplikacija ne prikazuje tuđi sadržaj (filmove, muziku, članke) |
| Age Rating | vidi tačku 4 |
| Privacy Policy URL | `https://fourthwave.info/sanko/privatnost.html` (u **App Privacy**) |

## 4. Starosna ocjena (Age Rating)

Apple iz odgovora sam izračuna ocjenu. Odgovori su isti kao za Google Play: jedino „da” je
spominjanje alkohola, jer se nazivi pića (pivo, vino, rakija) vide kao artikli lokala.

| Dio upitnika | Pitanje | Odgovor |
|---|---|---|
| In-App Controls | Parental Controls | No |
| | Age Assurance | No |
| Capabilities | Unrestricted Web Access | No (linkovi se otvaraju u Safariju, aplikacija nema svoj preglednik) |
| | User-Generated Content | No (napomene na narudžbama vide samo radnici istog lokala) |
| | Social Media | No |
| | Messaging and Chat | No |
| | Shared Location | No |
| | Advertising | No |
| Mature Themes | Profanity or Crude Humor | None |
| | Horror/Fear Themes | None |
| | **Alcohol, Tobacco, or Drug Use or References** | **Infrequent** |
| | Dating and Relationships | None |
| Medical or Wellness | sva pitanja | None / No |
| Sexuality or Nudity | sva pitanja | None |
| Violence | sva pitanja | None |
| Chance-Based Activities | Gambling, Simulated Gambling, Contests, Loot Boxes | No / None |

Očekivana ocjena je **13+**, jer Apple rijetko spominjanje alkohola stavlja u 13+. To je u redu,
jer aplikaciju ionako koriste odrasli radnici lokala.

Ako bude pitanje **Made for Kids**, odgovor je No.

## 5. App Privacy

Ovo je Appleova verzija Googleovog „Data safety”. Podaci su isti kao u politici privatnosti.

**Data Collection:** *Yes, we collect data from this app.*

| Kategorija → vrsta | Šta je to u Šanku |
|---|---|
| Contact Info → **Name** | ime radnika koje upiše gazda |
| Contact Info → **Email Address** | e-mail naloga gazde |
| Financial Info → **Other Financial Info** | promet, gotovina, kartice, rashod, prodajne i nabavne cijene |
| Identifiers → **Device ID** | slučajna oznaka uređaja koju aplikacija napravi pri instalaciji |
| Other Data → **Other Data Types** | artikli, stanje robe, smjene, narudžbe sa napomenama, stolovi, povezani Telegram razgovor |

Za **svaku** od tih pet vrsta Apple postavlja ista tri pitanja:

| Pitanje | Odgovor |
|---|---|
| Kako se koristi (*purposes*) | samo **App Functionality** (rad aplikacije, prijava, zaštita od pogađanja PIN-a) |
| Da li je povezano sa korisnikom (*linked to the user's identity*) | **Yes** (smjena i narudžba nose ime radnika, nalog gazde nosi e-mail) |
| Da li se koristi za praćenje (*used for tracking*) | **No** |

**Ne označava se:**
- lokacija, kontakti, zdravlje, fotografije i video, zvuk;
- istorija pregledanja i pretraga, kupovine;
- podaci o korištenju i dijagnostika: nema analitike ni izvještaja o padovima;
- osjetljivi podaci.

IP adresa pri neuspješnoj prijavi se ne prijavljuje posebno. Apple nema tu vrstu, osim ako se
iz IP adrese određuje lokacija, a mi to ne radimo.

Supabase je obrađivač podataka po našem nalogu, a ne „treća strana” koja podatke koristi za
sebe, pa se dijeljenje ne prijavljuje.

## 6. Cijena i dostupnost (Pricing and Availability)

- **Price:** Free (0). Pretplata se plaća van aplikacije, po ugovoru sa lokalom.
- **Availability:** Bosna i Hercegovina. Po želji i susjedne zemlje.
- **Zemlje EU (npr. Hrvatska, Slovenija):** Apple tada traži **status trgovca** po Zakonu o
  digitalnim uslugama (*Digital Services Act, Trader Status*). Firma je trgovac, pa se na
  stranici javno prikazuju adresa, telefon i e-mail firme. Ako aplikacija ide samo u BiH, to
  pitanje se ne postavlja.

## 7. Demo lokal za recenzenta (radi Kenan, na produkcijskoj bazi)

Recenzent pregleda pravu verziju, a ona radi sa produkcijskom bazom. Zato mu treba lokal u
produkciji.

U panelu superadmina napraviti kafić, npr. **„Demo”**. Može se koristiti isti demo lokal i za
Google Play. U njemu:
- **pretplata** da ne istekne dok je aplikacija u prodavnici, jer Apple pregleda svako izdanje;
- **8 do 10 artikala**, npr. kafa, sok, voda, pivo, sa cijenama;
- **jedan radnik** sa PIN-om, koji može započeti smjenu. Prije slanja provjeriti na telefonu
  da sa tim PIN-om ide „Započni smjenu”;
- **nalog gazde** (e-mail i lozinka) za taj lokal;
- po želji jedna zaključena smjena, da obračun gazde ne bude prazan.

## 8. App Review Information

Na stranici verzije, pri dnu.

| Polje | Vrijednost |
|---|---|
| Sign-In Required | **Yes** |
| User Name | e-mail demo gazde |
| Password | lozinka demo gazde (upisuje Kenan) |
| Contact Information | ime, prezime, telefon i e-mail osobe koju Apple može pozvati |
| Notes | tekst ispod, sa upisanim kodom lokala i PIN-om |

Napomena je na engleskom, jer je recenzenti čitaju na engleskom:

```
Šanko is a business tool for cafés and bars in Bosnia and Herzegovina. The app is in Bosnian.

Accounts are not created in the app. Alpha Code d.o.o. sets up each venue under a contract with the venue owner, and the owner adds the staff. The venue pays us directly for the service, outside the app (an enterprise service sold to businesses for their staff, guideline 3.1.3(c)). Nothing can be bought in the app.

DEMO VENUE "Demo"

1) Staff (waiter) app
- On the first screen ("Ko koristi ovaj telefon?") tap "Konobar" (Waiter).
- Enter the venue code ______ and tap "Dalje" (Next).
- Enter the staff PIN ____.
- Tap "Započni smjenu" (Start shift).
- The staff member then takes orders at the table ("Nova narudžba"), and at the end of the shift enters expenses, stock count and cash handover ("Obračun").

2) Owner app
- On the first screen tap "Gazda" (Owner). From the waiter screens, "Gazda? Prijava e-mailom" leads to the same sign-in.
- Sign in with the user name and password above.
- The owner sees shift reports (Obračun), monthly reports (Izvještaj), stock (Stanje), items (Artikli), staff (Radnici) and tables (Stolovi).

Account deletion: the owner can remove a staff member in the app (Radnici). Deletion of the whole venue account and all its data is requested by e-mail to info@alphacode.ba, as described in the privacy policy linked in the app.

The app works offline and sends the data when the connection returns. Starting a shift needs internet.
```

## 9. Verzija i slanje na pregled

1. Prije svakog slanja povećati broj iza `+` u `pubspec.yaml` (trenutno `1.1.0+2`).
2. Napraviti potpisanu verziju na Macu i poslati je u TestFlight (vidi
   `docs/OBJAVA_PRODAVNICE.md`). Apple je obradi za 10 do 30 minuta.
3. **TestFlight:** dodati sebe i Adema kao interne testere i isprobati na pravom iPhoneu, sa
   demo lokalom.
4. Na stranici verzije:
   - tekstovi iz `OPIS.md`;
   - 8 slika iz `grafika/`;
   - u dijelu **Build** izabrati verziju iz TestFlighta;
   - App Review Information iz tačke 8.
5. **Release:** preporuka je *Manually release this version*, da se objava pusti kad lokali
   budu spremni.
6. **Add for Review → Submit.** Pregled obično traje 1 do 2 dana. Ako Apple nešto odbije, razlog
   stiže u **App Review → Messages**.

## Nakon objave

- **Svako novo izdanje:**
  - povećati verziju u `pubspec.yaml`;
  - napraviti novu verziju u App Store Connectu;
  - popuniti „What's New”;
  - poslati na pregled.
- **Nova migracija baze:** prvo SQL na produkcijsku bazu, tek onda izdanje.
- **Demo lokal** ostaje aktivan.
