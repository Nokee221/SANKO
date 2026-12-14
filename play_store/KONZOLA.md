# Šanko na Google Play: korak po korak

Redoslijed: ključ za potpis → politika privatnosti → paket (.aab) → Play Console.
Tekstovi za stranicu su u `OPIS.md`, a slike u `grafika/`.

## 1. Ključ za potpis (jednom, radite ga vi)

Google svako ažuriranje prima samo ako je potpisano istim ključem. **Ključ i lozinku čuvajte
na dva sigurna mjesta** (npr. USB i šifrovani Drive). Bez njih se aplikacija ne može ažurirati,
dok Google ne odobri zamjenu ključa, a to traje danima.

U PowerShellu (lozinku birate i upisujete sami; dva puta, i za ključ i za skladište):

```powershell
keytool -genkey -v -keystore "$env:USERPROFILE\sanko-upload.jks" -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

Za ime i firmu upišite svoje podatke. Zatim napravite fajl `android/key.properties`:

```
storePassword=LOZINKA_KOJU_STE_IZABRALI
keyPassword=LOZINKA_KOJU_STE_IZABRALI
keyAlias=upload
storeFile=C:/Users/Cosa/sanko-upload.jks
```

`key.properties` i `.jks` su u `.gitignore` i nikad ne idu na GitHub. Kad je fajl tu,
`flutter build appbundle` sam potpisuje izdanje tim ključem.

## 2. Politika privatnosti na webu

Stranica je na `https://fourthwave.info/sanko/privatnost.html`. Objavljuje se sa sajtom (repozitorij
`dime999/ForthWaveWebSite`, fajl `sanko/privatnost.html`), a `docs/privatnost.html` je ista kopija
uz kod. Pri izmjeni promijenite oba fajla i datum na vrhu.

Na istu adresu vodi link u aplikaciji (`lib/ui/privacy_link.dart`), pa se adresa ne smije mijenjati
bez novog izdanja.

## 3. Paket za Google Play

```powershell
flutter build appbundle
```

Rezultat: `build/app/outputs/bundle/release/app-release.aab`. Za svako novo izdanje se u
`pubspec.yaml` povećava broj iza `+` (npr. `1.0.0+1` → `1.0.1+2`).

## 4. Play Console

### 4.1 Nova aplikacija
**Sve aplikacije → Napravi aplikaciju**
- Naziv: `Šanko – knjiga šanka`
- Zadani jezik: bosanski, ako ga nudi; inače hrvatski (hr-HR)
- Aplikacija ili igra: **Aplikacija** · Besplatna ili plaćena: **Besplatna** (pretplata se plaća van aplikacije)
- Potvrdite smjernice i izvozne zakone.

### 4.2 Postavljanje aplikacije (*Dashboard → Set up your app*)

**Pristup aplikaciji (App access):** *Sve ili dio funkcija je ograničen*. Recenzent mora ući, pa mu
napravite **demo lokal** na produkcijskoj bazi (panel superadmina → novi kafić, npr. „Demo Google”),
sa nekoliko artikala i jednim radnikom. U obrazac upišite:
- Uputstvo: „Pri pokretanju izaberite Konobar, upišite kod lokala i PIN. Za admin panel izaberite Gazda i prijavite se e-mailom.”
- Kod lokala: `______`, PIN radnika: `____`
- E-mail i lozinka demo gazde: `______` / `______`

Demo lokal ostavite aktivnim (pretplata da ne istekne) dok je aplikacija na Playu, jer Google
ponovo pregleda svako izdanje.

**Reklame (Ads):** Ne, aplikacija nema reklama.

**Ocjena sadržaja (Content rating):** e-mail za kontakt, kategorija *Sve ostale vrste aplikacija*
(*All other app types*). Na pitanja o nasilju, seksualnosti, jeziku i kockanju: **Ne**.
Na pitanje o alkoholu: **Da, samo spominjanje**, jer se nazivi pića (pivo, vino, rakija) vide kao
artikli lokala. Aplikacija ne prodaje alkohol niti ga reklamira. Korisnici ne komuniciraju
međusobno, ne dijeli se lokacija, nema digitalnih kupovina.

**Ciljna publika (Target audience):** samo **18 i više**. Aplikacija nije za djecu.

**Sigurnost podataka (Data safety):**

| Pitanje | Odgovor |
|---|---|
| Da li aplikacija prikuplja ili dijeli podatke? | **Da** |
| Da li su svi podaci šifrovani u prijenosu? | **Da** (HTTPS) |
| Mogu li korisnici tražiti brisanje podataka? | **Da**, e-mailom (vidi politiku privatnosti) |
| Lični podaci → **Ime** | prikuplja se (ime radnika); funkcionalnost aplikacije; obavezno |
| Lični podaci → **E-mail adresa** | prikuplja se (nalog gazde); upravljanje nalogom; obavezno |
| Finansijski podaci → **Ostali finansijski podaci** | prikuplja se (promet, gotovina, kartice, rashod lokala); funkcionalnost aplikacije; obavezno |
| ID-ovi uređaja ili drugi ID-ovi | prikuplja se (slučajna oznaka uređaja); funkcionalnost aplikacije, sigurnost i sprečavanje prevara; obavezno |
| Dijeljenje sa trećim stranama | **Ne** (Supabase je pružalac usluge koji obrađuje podatke po vašem nalogu, to se ne računa kao dijeljenje) |
| Lokacija, kontakti, fotografije, zdravlje, poruke, istorija pregledanja, podaci o aplikaciji i padovima | **Ne** |

Uz *Brisanje naloga*: nalog se ne pravi u aplikaciji nego ga otvarate vi, ali Google svejedno
može tražiti link. Navedite `https://fourthwave.info/sanko/privatnost.html#brisanje`.

**Finansijske funkcije:** *Aplikacija ne nudi finansijske funkcije* (vodi evidenciju, ne plaćanja ni kredite).

**Zdravlje, vijesti, vladine aplikacije:** Ne.

**Politika privatnosti:** `https://fourthwave.info/sanko/privatnost.html`

### 4.3 Stranica u trgovini
Tekstovi iz `OPIS.md`. Slike iz `grafika/`: ikona, naslovna grafika i 8 snimaka telefona.
Kategorija: **Poslovanje**.

### 4.4 Testiranje i objava
1. **Testiranje → Interno testiranje → Napravi izdanje**: učitajte `app-release.aab`.
   Prihvatite **Play App Signing** (Google čuva glavni ključ, vi samo upload ključ iz koraka 1).
2. Dodajte sebe i Adema kao testere, instalirajte preko linka i provjerite rad.
3. **Lični (personal) nalog otvoren poslije novembra 2023.** mora prije objave imati
   **zatvoreno testiranje sa najmanje 12 testera kroz 14 dana**, za svaku novu aplikaciju.
   Ako su vaše dvije aplikacije morale proći kroz to, i ova mora. Nalog firme to nema.
4. **Produkcija → Napravi izdanje** → isti .aab → **Pošalji na pregled**.
   Pregled traje od nekoliko sati do sedam dana.

## Nakon objave
- Svako novo izdanje: povećati verziju u `pubspec.yaml`, `flutter build appbundle`, novo izdanje u konzoli.
- Kad baza dobije novu migraciju: prvo SQL na produkcijsku bazu, pa tek onda izdanje na Playu.
