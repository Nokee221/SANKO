"""Pravi izdanje za Windows: izdanja/windows/SankoSetup.exe i SQL kojim se objavljuje.

Prije pokretanja upišite novu verziju u pubspec.yaml i lib/verzija.dart.
Treba Inno Setup 6 (https://jrsoftware.org/isdl.php). Iz korijena projekta:

    python tool/izdanje_windows.py --opis "Šta je novo, jedna rečenica"

Cijeli postupak objave je u windows/instaler/IZDANJE.md.
"""

import argparse
import hashlib
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "izdanja" / "windows"
RELEASES = "https://github.com/dime999/ForthWaveWebSite/releases/download"
# Javni bucket na DEV projektu, samo za probu ažuriranja.
DEV_FILES = "https://jobfjsfmpjzrakkoptis.supabase.co/storage/v1/object/public/izdanja"


def version() -> str:
    pubspec = re.search(r"^version:\s*(\d+\.\d+\.\d+)", (ROOT / "pubspec.yaml").read_text("utf-8"), re.M)
    code = re.search(r"defaultValue: '([^']+)'", (ROOT / "lib/verzija.dart").read_text("utf-8"))
    if not pubspec or not code or pubspec[1] != code[1]:
        sys.exit("Verzija u pubspec.yaml i lib/verzija.dart nije ista.")
    return code[1]


def inno() -> str:
    found = [
        shutil.which("ISCC"),
        *(
            Path(os.environ.get(base, "")) / sub / "Inno Setup 6" / "ISCC.exe"
            for base, sub in (("ProgramFiles(x86)", ""), ("ProgramFiles", ""), ("LOCALAPPDATA", "Programs"))
        ),
    ]
    for path in found:
        if path and Path(path).is_file():
            return str(path)
    sys.exit("Nema Inno Setup 6. Instalirajte ga sa https://jrsoftware.org/isdl.php")


def quote(text: str) -> str:
    return "'" + text.replace("'", "''") + "'"


def publish_sql(v: str, minimum: str | None, url: str, setup: Path, notes: str) -> str:
    digest = hashlib.sha256(setup.read_bytes()).hexdigest()
    print(f"\nInstaler: {setup} ({setup.stat().st_size / 1e6:.1f} MB)\nSHA-256:  {digest}")
    return (
        "insert into private.app_releases (platform, version, min_version, url, sha256, notes) values (\n"
        f"  'windows', '{v}', {quote(minimum) if minimum else 'null'},\n"
        f"  '{url}',\n"
        f"  '{digest}',\n"
        f"  {quote(notes)}\n"
        ");\n"
        "select public.app_release('windows');\n"
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--opis", default="", help="šta je novo; piše u traci za ažuriranje")
    parser.add_argument("--obavezno-ispod", help="verzije starije od ove moraju na ažuriranje")
    parser.add_argument("--dev", action="store_true", help="probni instaler za DEV bazu; ne objavljuje se")
    parser.add_argument("--verzija", help="samo uz --dev: viša verzija, za probu ažuriranja")
    args = parser.parse_args()
    if args.obavezno_ispod and not re.fullmatch(r"\d+\.\d+\.\d+", args.obavezno_ispod):
        sys.exit("--obavezno-ispod mora biti verzija, npr. 1.2.0")
    if args.verzija and not (args.dev and re.fullmatch(r"\d+\.\d+\.\d+", args.verzija)):
        sys.exit("--verzija ide samo uz --dev i mora biti npr. 1.2.0")

    v = args.verzija or version()
    iscc = inno()
    changed = subprocess.run(
        ["git", "status", "--porcelain", "--untracked-files=no", "--", ".", ":!windows/flutter"],
        cwd=ROOT, capture_output=True, text=True, check=True,
    ).stdout.strip()
    if changed:
        print(f"PAŽNJA: izdanje sadrži izmjene koje nisu commitane:\n{changed}\n")

    # Čist folder, da u instaler ne uđu ostaci ranije izgradnje. Bez --dart-define: produkcijska baza.
    build = "flutter build windows --release" + (" --dart-define=SANKO_DB=dev" if args.dev else "")
    if args.verzija:
        build += f" --build-name={v} --dart-define=SANKO_VERZIJA={v}"
    release = ROOT / "build/windows/x64/runner/Release"
    shutil.rmtree(release, ignore_errors=True)
    subprocess.run(build, cwd=ROOT, shell=True, check=True)

    OUT.mkdir(parents=True, exist_ok=True)
    dev = ["/DDev"] if args.dev else []
    subprocess.run([iscc, "/Qp", f"/DAppVersion={v}", *dev, str(ROOT / "windows/instaler/sanko.iss")], check=True)
    if args.dev:
        setup = OUT / f"SankoSetup-DEV-{v}.exe"
        (OUT / "SankoSetup-DEV.exe").replace(setup)
        sql = OUT / f"objavi_DEV_{v}.sql"
        text = (
            f"-- SAMO DEV BAZA (jobfjsfmpjzrakkoptis). Poslije ovoga u bucket „izdanja” ubaciti {setup.name}.\n"
            "insert into storage.buckets (id, name, public) values ('izdanja', 'izdanja', true)\n"
            "on conflict (id) do nothing;\n\n"
        ) + publish_sql(v, args.obavezno_ispod, f"{DEV_FILES}/{setup.name}", setup, args.opis)
    else:
        sql = OUT / f"objavi_{v}.sql"
        text = (
            f"-- Objava verzije {v}. Pokrenuti tek kad je SankoSetup.exe na GitHubu (tag sanko-v{v}).\n"
        ) + publish_sql(v, args.obavezno_ispod, f"{RELEASES}/sanko-v{v}/SankoSetup.exe", OUT / "SankoSetup.exe", args.opis)
    sql.write_text(text, encoding="utf-8")
    print(f"Objava:   {sql}")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    main()
