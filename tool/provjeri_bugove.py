"""Pokreće sve automatske testove bugova iz izvještaja 07.12.2026. i složi ih po broju.

Pokretanje iz korijena projekta:  python tool/provjeri_bugove.py

Testovi bugova su oni čiji naziv počinje sa „Bug N:” (ili „Bug N i M:”). Za svaki bug
1–23 skripta kaže: OK, NIJE OK, ili da test postoji samo na serveru (SQL test u
supabase/testovi/test_ispravke_izvjestaja.sql) ili samo ručno (koraci u
POPRAVKE_nacin-rada.md).
"""

import json
import re
import shutil
import subprocess
import sys

BUGS = {
    1: "Narudžba poslije zaključenja smjene se gubi",
    2: "Storno narudžbe koju je šank već završio",
    3: "Poslije preuzimanja stari šef i dalje radi kao šef",
    4: "Isti radnik na dva uređaja",
    5: "Poslije odjave radnik ostaje prijavljen na serveru",
    6: "Uređaj ne vidi smjenu koju je otvorio drugi radnik",
    7: "Konobar ne može poništiti „Završi moju smjenu”",
    8: "„Više konobara” se mijenja usred smjene",
    9: "„Moje narudžbe” i „Moja prodaja” po danu, ne po smjeni",
    10: "Telefon ne vidi robu koju gazda doda tokom smjene",
    11: "Šank ne zna da je narudžba stornirana",
    12: "Storno se nudi za narudžbu iz zaključene smjene",
    13: "Šank i „U toku” vuku narudžbe iz prethodnih smjena",
    14: "Brojevi narudžbi kreću od 1 u ponoć",
    15: "Poruka prethodnog radnika ostaje na uređaju",
    16: "Desktop: tastatura i miš",
    17: "Pločica artikla nije siva odmah poslije narudžbe",
    18: "„Dodaj na stanje”: „Sada na stanju” nije trenutno stanje",
    19: "Stornirane narudžbe su pod „Gotove”",
    20: "Negativno „Za predati”",
    21: "Jedna odbijena smjena blokira sve kasnije",
    22: "Obračun: predaja ne poredi narudžbe sa prebrojanim",
    23: "Obračun: negativan iznos na STANJU bez upozorenja",
}

# Popravka je (i) na serveru: provjerava je SQL test na DEV bazi.
SERVER = {1, 2, 4, 7, 8, 9, 11, 14}
# Samo tekst u gazdinoj aplikaciji: provjerava se ručno.
MANUAL = {18}

NAME = re.compile(r"Bug (\d+(?: i \d+)*):")


def main() -> None:
    flutter = shutil.which("flutter")
    if flutter is None:
        sys.exit("Nije nađen flutter.")
    print("Pokrećem testove bugova (flutter test --plain-name \"Bug \")...")
    run = subprocess.run(
        [flutter, "test", "--reporter", "json", "--plain-name", "Bug "],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    names: dict[int, str] = {}
    results: dict[int, list[tuple[str, bool]]] = {}
    for line in run.stdout.splitlines():
        try:
            event = json.loads(line)
        except json.JSONDecodeError:
            continue
        if event.get("type") == "testStart":
            names[event["test"]["id"]] = event["test"]["name"]
        elif event.get("type") == "testDone" and not event.get("hidden"):
            name = names.get(event["testID"], "")
            match = NAME.search(name)
            if not match:
                continue
            ok = event.get("result") == "success" and not event.get("skipped")
            for number in re.findall(r"\d+", match.group(1)):
                results.setdefault(int(number), []).append((name, ok))

    failed = 0
    print()
    for number, title in BUGS.items():
        tests = results.get(number, [])
        if tests:
            ok = all(passed for _, passed in tests)
            status = f"OK ({len(tests)} test{'a' if len(tests) > 1 else ''})" if ok else "NIJE OK"
            if not ok:
                failed += 1
        elif number in MANUAL:
            status = "ručno (koraci u POPRAVKE_nacin-rada.md)"
        elif number in SERVER:
            status = "samo SQL test na DEV bazi"
        else:
            status = "NEMA TESTA"
            failed += 1
        extra = " + SQL test" if tests and number in SERVER else ""
        print(f"Bug {number:>2}  {status}{extra}  - {title}")
        for name, passed in tests:
            if not passed:
                print(f"         pao: {name}")
    print()
    if failed:
        print(f"NIJE SVE U REDU: {failed} bug(ova) sa greškom ili bez testa.")
        sys.exit(1)
    print("SVE U REDU. Serverski dio: pokrenite supabase/testovi/test_ispravke_izvjestaja.sql na DEV bazi.")


if __name__ == "__main__":
    main()
