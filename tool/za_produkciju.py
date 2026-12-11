"""Spaja migracije koje čekaju produkciju u jedan fajl: izdanja/produkcija_kasa.sql.

Popis je u supabase/ZA_PRODUKCIJU.md; kad dodate migraciju tamo, dodajte je i ovdje.
Pokreće se iz korijena projekta:  python tool/za_produkciju.py
"""

from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# Redom kako se pokreću na produkciji (1 i 2 su dati ranije u produkcija_2026-11-29.sql).
PENDING = [
    "20261130000000_prodano_iz_narudzbi.sql",
    "20261130010000_dodaj_na_stanje.sql",
    "20261202000000_preuzimam.sql",
    "20261202010000_storno.sql",
    "20261202020000_vise_konobara.sql",
    "20261202030000_sef_smjene.sql",
    "20261203000000_uredjaj_i_prodaja_konobara.sql",
    "20261203010000_prodaja_konobara_svi_lokali.sql",
    "20261203020000_statistika_konobara.sql",
    "20261204000000_nacin_rada.sql",
    "20261208000000_ispravke_izvjestaja.sql",
    "20261208010000_ispravke_izvjestaja_2.sql",
    "20261208020000_ispravke_izvjestaja_3.sql",
    "20261209000000_kuhinja.sql",
    "20261210000000_kuhar.sql",
    "20261212000000_verzija_aplikacije.sql",
]


def main() -> None:
    out = ROOT / "izdanja" / "produkcija_kasa.sql"
    out.parent.mkdir(exist_ok=True)
    parts = [
        "-- Šanko: migracije za produkcijsku bazu, redom (vidi supabase/ZA_PRODUKCIJU.md).\n"
        "-- Prije: kopija baze i provjera šta produkcija već ima. Pokretati kad je lokal zatvoren.\n"
    ]
    for name in PENDING:
        sql = (ROOT / "supabase" / "migrations" / name).read_text(encoding="utf-8")
        parts.append(f"\n-- ===================== {name} =====================\n{sql}")
    out.write_text("".join(parts), encoding="utf-8")
    print(f"Napravljeno: {out.relative_to(ROOT)} ({len(PENDING)} migracija)")


if __name__ == "__main__":
    main()
