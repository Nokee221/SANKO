# Objava Šanka u prodavnicama

Checklista za Google Play, Apple App Store i Microsoft Store. Oznaka **[kod]** znači da je to urađeno ili se radi u repozitoriju. Oznaka **[ti]** znači da to moraš uraditi sam (nalozi, plaćanje, tajne, slike, tekstovi).

## Trenutno stanje (decembar 2026.)

| | Android | iOS | Windows |
|---|---|---|---|
| Oznaka aplikacije | `com.alphacodesolutions.sanko` | `com.alphacodesolutions.sanko` | dobija se iz Partner Centera |
| Ime na ekranu | Šanko | Šanko | Šanko |
| Verzija | `version: 1.1.1+3` u `pubspec.yaml` | isto | `msix_version: 1.1.1.0` |
| Potpisivanje | `android/key.properties` + `.jks` (oba van gita) | Apple certifikat u Xcodeu | Store sam potpisuje |
| Ikonica | logo šoljice | logo šoljice (napravljen iz `assets/brand/logo.png`) | `app_icon.ico` + `logo_path` |
| Dozvole | samo `INTERNET` | ne traži nijednu | `internetClient` |

**Verzija:** prije svakog slanja povećaj broj iza `+` u `pubspec.yaml` (npr. `1.0.1+2`). Google Play i App Store odbijaju isti build broj dvaput. Za Windows povećaj `msix_version` (zadnja cifra mora ostati 0).

**Oznaka `com.alphacodesolutions.sanko`:** odabrana po pravilu ostalih aplikacija firme Alpha Code d.o.o. Nakon prve objave na Google Playu i App Storeu više se ne može mijenjati.

---

## Zajedničko za sve tri prodavnice [ti]

- [ ] **Politika privatnosti na javnom linku.** Tekst već postoji u `docs/privatnost.html`; postavi ga na stalni HTTPS link (npr. `https://tvoja-domena/privatnost`). Sve tri prodavnice traže taj link.
- [ ] **Link za podršku** (stranica ili e-mail za kontakt).
- [ ] **Tekstovi:** kratki opis (do 80 znakova za Play), puni opis, ključne riječi (App Store), kategorija: *Business / Poslovanje*.
- [ ] **Screenshotovi** (vidi pojedinačne prodavnice). Mogu se napraviti iz testova sa `SANKO_SHOTS=1` ili sa uređaja.
- [ ] **Probni nalog za pregled.** Recenzenti moraju ući u aplikaciju: napravi probni lokal sa gazdom i konobarom na produkcijskoj bazi i upiši korisničko ime/lozinku u polje za recenzente (Play: *App access*, Apple: *App Review Information*, Microsoft: *Notes for certification*).
- [ ] **Brisanje naloga.** Apple (i Google za aplikacije sa nalozima) traži da korisnik može zatražiti brisanje naloga. Pošto naloge pravi gazda/superadmin, a ne korisnik sam, dovoljan je link ili e-mail za brisanje naveden u politici privatnosti, ali to treba pisati u tekstu politike.

---

## Google Play

### Tehnički dio [kod]
- [x] `applicationId` i `namespace`: `com.alphacodesolutions.sanko` (`android/app/build.gradle.kts`).
- [x] Release potpis čita `android/key.properties`; fajl i `*.jks` su u `.gitignore`.
- [x] Dozvole: samo `INTERNET`.
- [x] Ikonica: logo šoljice u `android/app/src/main/res/mipmap-*`.
- Napomena: ako `key.properties` ne postoji, release se potpisuje probnim (debug) ključem. Takav `.aab` Play odbija, pa provjeri da fajl postoji prije builda.

### Šta moraš ti
- [ ] Google Play Console nalog (jednokratno 25 USD): https://play.google.com/console
- [ ] Ako je nalog lični (ne firma), Google traži zatvoreno testiranje sa najmanje 12 testera tokom 14 dana prije javne objave. Firma (D-U-N-S broj) to preskače.
- [ ] **Keystore** (jednom, i čuvaj ga zauvijek, sa rezervnom kopijom van računara):
  ```powershell
  keytool -genkey -v -keystore C:\Users\Cosa\sanko-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
  ```
  Zatim napravi `android/key.properties` (ne commita se):
  ```properties
  storePassword=LOZINKA
  keyPassword=LOZINKA
  keyAlias=upload
  storeFile=C:/Users/Cosa/sanko-upload.jks
  ```
- [ ] U Play Consoleu uključi **Play App Signing** (preporučeno; ovaj ključ je tada samo „upload key“).
- [ ] Popuni: *Data safety* (šalju se podaci o smjenama i prodaji na server, šifrovano HTTPS-om, ne dijele se sa trećim stranama), *Content rating* upitnik, *Target audience* (18+ / poslovna aplikacija), *Ads*: nema reklama.
- [ ] Grafika: ikonica 512×512 (može `assets/brand/logo.png`), **feature graphic 1024×500**, najmanje 2 screenshota telefona; za tablete po 1 screenshot 7" i 10" ako želiš da se nudi na tabletima.

### Build
```powershell
flutter build appbundle --release
```
Fajl za slanje: `build/app/outputs/bundle/release/app-release.aab`.

---

## Apple App Store

### Tehnički dio [kod]
- [x] Bundle ID: `com.alphacodesolutions.sanko`, minimalni iOS 15.0 (bio je 13; Flutter ga je sam podigao pri prevođenju na Macu).
- [x] Samo za iPhone (`TARGETED_DEVICE_FAMILY = 1`). Na iPadu se iPhone verzija može instalirati, u telefonskom prikazu. Ako se kasnije doda iPad, trebaju i slike za iPad 13" i provjera rasporeda.
- [x] Lokalna baza je u `Library/Application Support/baza`, koju `AppDelegate.swift` isključi iz iCloud kopije. Kopija bi na novom iPhoneu vodila istu smjenu sa dva mjesta (isto kao isključena rezervna kopija na Androidu).
- [x] Ime ispod ikonice: **Šanko** (`CFBundleDisplayName`).
- [x] `ITSAppUsesNonExemptEncryption = false` (samo HTTPS), pa nema pitanja o enkripciji pri svakom slanju.
- [x] Ikonice napravljene iz logotipa (bez providnosti, kako Apple traži). Logo je 512×512, pa je 1024 ikonica uvećana; ako postoji original u većoj rezoluciji, zamijeni `Icon-App-1024x1024@1x.png` njime.
- [x] Opisi dozvola (`NS…UsageDescription`) nisu potrebni: aplikacija ne koristi kameru, lokaciju ni galeriju; biranje fajla i dijeljenje idu preko sistemskih prozora.
- [ ] *Privacy manifest* (`PrivacyInfo.xcprivacy`): paketi (`shared_preferences`, `path_provider`, `sqflite`…) donose svoje. Ako Xcode pri slanju prijavi upozorenje „missing privacy manifest“, dodaj fajl u Xcodeu (File → New → App Privacy) i navedi `NSPrivacyAccessedAPICategoryUserDefaults` sa razlogom `CA92.1`.

### Šta moraš ti
Korak po korak za App Store Connect (App Privacy, starosna ocjena, demo lokal, napomena za recenzenta) je u `app_store/KONZOLA.md`, a tekstovi za stranicu u `app_store/OPIS.md`.

- [x] **Mac sa Xcodeom.** Na Macu su Xcode 26.3 i Flutter 3.47.9; produkcijska verzija se prevodi bez greške. iOS build se ne može napraviti na Windowsu (alternativa: Codemagic ili GitHub Actions sa macOS mašinom).
- [ ] Apple Developer Program (99 USD godišnje): https://developer.apple.com/programs/ — kao firma treba D-U-N-S broj.
- [ ] U Xcodeu (`ios/Runner.xcworkspace`) → Runner → *Signing & Capabilities*: izaberi svoj **Team** (tada se `DEVELOPMENT_TEAM` upiše u projekat) i ostavi *Automatically manage signing*.
- [ ] U App Store Connectu napravi aplikaciju sa bundle ID `com.alphacodesolutions.sanko`.
- [ ] *App Privacy* upitnik (isti podaci kao Data safety kod Googlea), starosna oznaka, kategorija *Business*.
- [x] Screenshotovi: 8 slika 1206×2622 u `app_store/grafika/` (pravi ih `tool/app_store_grafika.py`). Za iPad ne trebaju dok je aplikacija samo za iPhone.
- [ ] Mac nije obavezan: iPhone verziju može napraviti i poslati u TestFlight Codemagic (500 besplatnih minuta mjesečno). Apple prima samo verzije napravljene u Xcodeu 26 ili novijem.
- [ ] Prije slanja na pregled isprobati aplikaciju na pravom iPhoneu preko TestFlighta.
- [ ] Probni nalog u *App Review Information*.

### Build (na Macu)
```bash
flutter build ipa --release
```
Zatim otvori `build/ios/archive/Runner.xcarchive` u Xcodeu (*Distribute App*) ili pošalji `build/ios/ipa/*.ipa` aplikacijom **Transporter**.

---

## Microsoft Store (Windows)

### Tehnički dio [kod]
- [x] `msix_config` u `pubspec.yaml`: ime Šanko, logo, dozvola `internetClient`, jezici, `store: true`.
- [x] Ime proizvoda u `windows/runner/Runner.rc`: Sanko.
- [ ] Alat `msix` još nije dodat u zavisnosti (to mijenja `pubspec.lock`). Dodaje se jednom:
  ```powershell
  flutter pub add --dev msix
  ```
- [ ] U `pubspec.yaml` otkomentariši i upiši `identity_name`, `publisher` i `publisher_display_name` iz Partner Centera.
- [x] `CompanyName` u `Runner.rc`: Alpha Code d.o.o.

### Šta moraš ti
- [ ] Microsoft Partner Center nalog (individualni je besplatan, firma jednokratno ~99 USD): https://partner.microsoft.com/dashboard
- [ ] **Rezerviši ime** „Šanko“ (ili „Šanko – knjiga šanka“ ako je zauzeto).
- [ ] Iz *Product management → Product identity* prepiši:
  - `Package/Identity/Name` → `identity_name`
  - `Package/Identity/Publisher` (`CN=…`) → `publisher`
  - `Package/Properties/PublisherDisplayName` → `publisher_display_name`
- [ ] Popuni: politika privatnosti (obavezna jer aplikacija koristi internet), starosna oznaka (IARC upitnik), najmanje 1 screenshot 1366×768 ili veći, opis.
- [ ] U *Notes for certification* upiši probni nalog.

### Build
```powershell
flutter build windows --release
```
```powershell
dart run msix:create
```
Fajl za slanje: `build/windows/x64/runner/Release/sanko.msix`. Store ga sam potpisuje, nije potreban vlastiti certifikat.

---

## Prije svakog izdanja
- [ ] Povećaj `version` u `pubspec.yaml` (i `msix_version`).
- [ ] Aplikacija pokazuje na **produkcijsku** Supabase bazu, i sve migracije iz `supabase/ZA_PRODUKCIJU.md` su puštene.
- [ ] `flutter analyze` i `flutter test` prolaze.
- [ ] Probni nalog za recenzente radi.
