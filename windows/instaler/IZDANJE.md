# Nova verzija desktop aplikacije

Korisnik prvi put skine `SankoSetup.exe` sa https://fourthwave.info/sanko/. Poslije toga
aplikacija sama provjerava ima li nova verzija (pri pokretanju i svaka 4 sata), skine je u
pozadini i na početnom ekranu ponudi „Ažuriraj”. Dok je na tom računaru smjena otvorena, ne nudi.

## Objava

1. Nova verzija u `pubspec.yaml` (i broj iza `+`) i `lib/verzija.dart`. Commit, merge u `main`.
2. Ako verzija traži migraciju, prvo nju pokrenuti na produkciji. Korisnici se ne ažuriraju isti
   dan, pa migracija mora raditi i sa prethodnom verzijom aplikacije.
3. Napraviti instaler i isprobati ga na računaru na kojem je prethodna verzija:
   ```powershell
   python tool/izdanje_windows.py --opis "Šta je novo, jedna rečenica"
   ```
4. Na https://github.com/dime999/ForthWaveWebSite/releases/new napraviti izdanje sa tagom
   `sanko-v1.2.0` (svoja verzija), priložiti `izdanja/windows/SankoSetup.exe` pod tim imenom i
   ostaviti uključeno „Set as the latest release”. Od tog trenutka ga daje i dugme na sajtu.
5. U Supabase SQL Editoru produkcije pokrenuti `izdanja/windows/objavi_1.2.0.sql`. Tek tada ga
   dobijaju postojeći korisnici.

Fajl na GitHubu se poslije objave ne mijenja: aplikacija odbija instaler čiji SHA-256 nije isti kao
u bazi. Za svaku izmjenu ide nova verzija.

## Proba na DEV bazi

`python tool/izdanje_windows.py --dev` napravi `SankoSetup-DEV-1.2.0.exe`. Instalira se kao „Šanko
DEV” pored prave aplikacije i radi na DEV bazi. Verzija piše u traci „DEV” u uglu.

Za probu samog ažuriranja napraviti i višu verziju:

```powershell
python tool/izdanje_windows.py --dev --verzija 1.2.1 --opis "Proba ažuriranja"
```

Na DEV bazi pokrenuti `objavi_DEV_1.2.1.sql`, pa u Storage → `izdanja` ubaciti instaler pod istim
imenom. Poslije probe red obrisati iz `private.app_releases` na DEV-u.

## Povlačenje lošeg izdanja

```sql
delete from private.app_releases where platform = 'windows' and version = '1.2.0';
```

Na GitHubu prethodno izdanje označiti kao „latest”. Ko je lošu verziju već instalirao, dobija
ispravku tek kao novu, višu verziju.

## Obavezno ažuriranje

`--obavezno-ispod 1.2.0` zaključa početni ekran starijih verzija dok se ne ažuriraju. Samo kad
stara verzija stvarno više ne može raditi sa serverom.

## Ne mijenjati

- `AppId` u `sanko.iss`: inače se nova verzija instalira pored stare.
- `CompanyName` i `ProductName` u `windows/runner/Runner.rc`: od njih zavisi folder lokalne baze, pa
  bi aplikacija poslije ažuriranja izgledala prazna.

## Upozorenje Windowsa

Instaler nije potpisan certifikatom, pa Windows pri prvom skidanju može pokazati „Windows protected
your PC”. Nastavlja se sa **More info → Run anyway**. Ažuriranja koja skida sama aplikacija
uglavnom prolaze bez upozorenja.
