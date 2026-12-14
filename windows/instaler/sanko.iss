; Instaler za Windows (Inno Setup 6). Pravi ga tool/izdanje_windows.py, koji daje AppVersion.
;
; AppId se nikad ne mijenja: po njemu nova verzija zamijeni staru umjesto da se instalira pored.
; Lokalni podaci (sanko.db) su u %APPDATA%\ba.sanko\sanko i instaler ih ne dira, ni pri
; deinstalaciji, jer tamo mogu biti smjene koje još nisu stigle na server.

#ifndef AppVersion
  #error Pokrenite preko tool/izdanje_windows.py
#endif

; DEV izdanje se instalira pored pravog i radi na DEV bazi (tool/izdanje_windows.py --dev).
#ifdef Dev
  #define Naziv "Šanko DEV"
  #define Folder "SankoDev"
  #define Fajl "SankoSetup-DEV"
  #define Id "{{B1F4D2A7-3E5C-4C1B-8F60-2D9A7C4E1F35}"
#else
  #define Naziv "Šanko"
  #define Folder "Sanko"
  #define Fajl "SankoSetup"
  #define Id "{{6E0C1B52-7C0B-4D0E-9A3B-5A4E0F6B21D7}"
#endif

[Setup]
AppId={#Id}
AppName={#Naziv}
AppVersion={#AppVersion}
AppVerName={#Naziv} {#AppVersion}
AppPublisher=FourthWave
AppPublisherURL=https://fourthwave.info/sanko/
VersionInfoVersion={#AppVersion}
; Instalacija za trenutnog korisnika: ni prva instalacija ni ažuriranje ne traže administratora.
PrivilegesRequired=lowest
DefaultDirName={localappdata}\Programs\{#Folder}
DisableDirPage=yes
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
CloseApplications=yes
RestartApplications=no
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\sanko.exe
UninstallDisplayName={#Naziv}
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
OutputDir=..\..\izdanja\windows
OutputBaseFilename={#Fajl}

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[InstallDelete]
; Resursi prethodne verzije kojih u novoj više nema.
Type: filesandordirs; Name: "{app}\data"

[Icons]
Name: "{autoprograms}\{#Naziv}"; Filename: "{app}\sanko.exe"
Name: "{autodesktop}\{#Naziv}"; Filename: "{app}\sanko.exe"

[Run]
; Prva instalacija: kućica na zadnjoj stranici.
Filename: "{app}\sanko.exe"; Description: "Pokreni {#Naziv}"; Flags: nowait postinstall skipifsilent
; Ažuriranje iz aplikacije (/SILENT): uvijek je ponovo otvori.
Filename: "{app}\sanko.exe"; Flags: nowait skipifnotsilent

[Messages]
SetupAppTitle=Instalacija
SetupWindowTitle=Instalacija: %1
ButtonNext=&Dalje
ButtonInstall=&Instaliraj
ButtonCancel=Odustani
ButtonFinish=&Završi
ExitSetupTitle=Prekid instalacije
ExitSetupMessage=Instalacija nije završena. Ako je sada prekinete, Šanko neće biti instaliran.%n%nPrekinuti instalaciju?
WizardReady=Instalacija programa Šanko
ReadyLabel1=Šanko će biti instaliran samo za vaš korisnički nalog. Lozinka administratora nije potrebna.
ReadyLabel2a=Kliknite Instaliraj za nastavak.
ReadyLabel2b=Kliknite Instaliraj za nastavak.
WizardPreparing=Priprema
PreparingDesc=Priprema instalacije programa [name].
WizardInstalling=Instaliranje
InstallingLabel=Sačekajte dok se [name] instalira na računar.
StatusClosingApplications=Zatvaranje aplikacije...
StatusExtractFiles=Kopiranje fajlova...
StatusCreateIcons=Pravljenje prečica...
StatusRunProgram=Završavanje instalacije...
FinishedHeadingLabel=Šanko je instaliran
FinishedLabelNoIcons=Šanko je instaliran na računar.
FinishedLabel=Šanko je instaliran. Otvarate ga prečicom na radnoj površini.
ClickFinish=Kliknite Završi za izlaz.
ConfirmUninstall=Ukloniti program %1 sa računara?
UninstalledAll=%1 je uklonjen sa računara.
