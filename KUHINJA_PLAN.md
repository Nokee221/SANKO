# Kuhinja: plan (grana `kuhinja`)

**Odluke (09.12.2026.):**
1. Jela su artikli; za svako jelo gazda upiše normativ (namirnice i količine). Prodano jelo
   skida namirnice sa stanja. U obračunu kuhinja je samo ukupno prodano iz kuhinje.
2. Ako neki radnik ima ulogu **Kuhar**, jela idu na ekran kuhinje, a pića na šank. Ako
   niko nema tu ulogu, sve ide na šank kao do sada.
3. Sve promjene baze idu i u ŠANKO produkciju: vode se u `supabase/ZA_PRODUKCIJU.md`,
   `supabase/PROMJENE_BAZE.md` i `tool/za_produkciju.py`.

## Nove vrste artikla

| Vrsta | Primjer | Na meniju konobara | Stanje | U obračunu |
|---|---|---|---|---|
| Komad (postoji) | KOLA | da | broji se | šank, po artiklu |
| Porcija (postoji) | KAFA 20 g | da | broji se (g/ml) | šank, po artiklu |
| **Jelo** (novo) | ĆEVAPI 10 | da, kartica „Kuhinja” | nema svoje stanje | **kuhinja, jedan iznos** |
| **Namirnica** (novo) | MESO (g), LEPINJA (kom) | ne | skida se po normativu | ne (samo zaliha) |

Normativ: ĆEVAPI 10 = 250 g MESO + 1 kom LEPINJA + 50 g LUK. Prodano 14 ćevapa skine
3500 g mesa, 14 lepinja i 700 g luka.

## Kako teče

1. **Gazda (Artikli):** dodaje namirnice (jedinica g, ml ili kom, početno stanje, nabavna
   cijena, minimum) i jela (cijena + normativ). Namirnice ulaze robe kao i pića (ULAZ).
2. **Konobar (telefon):** Narudžba dobija kartice „Pića” i „Kuhinja”.
3. **Kuhinja:** radnik sa ulogom Kuhar se prijavi na tabletu u kuhinji i vidi samo jela,
   sa stolom, napomenom i vremenom čekanja. „Gotovo” šalje konobaru „Sto 4: hrana je
   spremna”. „Nema danas” posivi jelo na telefonima. Bez kuhara jela idu na šank.
4. **Kraj smjene:** iznos kuhinje se računa sam iz narudžbi (više se ne upisuje ručno,
   osim u lokalu koji nema jela u meniju). Namirnice se ne broje svaku smjenu, nego se
   skidaju po normativu.
5. **Gazda:** Obračun pokazuje „Kuhinja: 342,00 KM” (sa historijom kao kod pića). Zaliha
   namirnica je na stranici Stanje, a namirnice ispod minimuma idu na listu Narudžba.
   Kad gazda prebroji namirnice (inventura), upiše stvarno stanje i vidi razliku.

## Koraci

Stanje 10.12.: koraci 1, 2 i 3 su urađeni (migracije `20261209000000_kuhinja.sql` i
`20261210000000_kuhar.sql`, testovi u `test/kuhinja_test.dart` i `test/kuhar_test.dart`).
Korak 4 slijedi.

1. **Baza i artikli:** nove vrste (jelo, namirnica), tabela normativa, jedinica „kom” za
   namirnice; gazda uređuje jela i normative u Artiklima.
2. **Kucanje jela:** kartica „Kuhinja” na telefonu; iznos kuhinje iz narudžbi u predaji i
   Obračunu; zaliha namirnica po normativu.
3. **Ekran kuhinje:** uloga Kuhar, podjela narudžbe (jela kuhinji, pića šanku),
   „Gotovo” i poruka konobaru, „Nema danas”.
4. **Zaliha namirnica:** Stanje, Narudžba (minimum), inventura sa razlikom.

Poslije svakog koraka: testovi, DEV skripta, upis za produkciju.

## Kako isprobati (DEV)

1. U SQL Editoru DEV baze pokrenuti `izdanja/dev/19_kuhinja.sql`.
2. U prodavačkom panelu, meni lokala → „Kuhinja” → Uključi (lokal bez otvorene smjene).
3. Gazda: Artikli → Novi artikal → „Namirnica” (npr. MESO u gramima, LEPINJA na komad), pa
   „Jelo” sa cijenom i normativom.
4. Konobar: Nova narudžba → kartica „Kuhinja” → jelo → Naruči.
5. Kraj smjene: na predaji piše „Kuhinja (kucana jela)” sa iznosom; ne upisuje se ručno.
   Gazda: Stanje → filter „Namirnice” pokazuje šta je ostalo poslije smjene.

Kuhar (korak 3, DEV skripta `izdanja/dev/20_kuhar.sql`):

6. Gazda: Radnici → Novi radnik → uloga „Kuhar” (vidi se samo uz uključenu kuhinju).
7. Kuhar se prijavi PIN-om: vidi samo jela iz narudžbi; „Gotovo” javlja konobaru
   („Jelo gotovo: Sto 2 · 2× ĆEVAPI”). „Nema danas” isključuje jelo do kraja dana.
8. Šank tada vidi samo pića. Narudžba je gotova kad su gotovi i šank i kuhinja; u
   „Moje narudžbe” piše npr. „Piće gotovo · jelo čeka”.
9. Bez kuhara sve ide na šank kao prije.

## Pazi: Mire i stare verzije

- Stara aplikacija (Mire, a963945) ne zna nove vrste artikla i pala bi kad ih vidi.
  Zato kuhinju lokalu uključuje prodavac (prekidač „Kuhinja” u panelu), i to tek kad su
  svi uređaji lokala (telefoni i aplikacija gazde) na novoj verziji. Bez prekidača gazda
  ne vidi „Jelo” i „Namirnica” u Artiklima, a konobari ne dobijaju jela u meniju.
- Lokal bez jela radi potpuno isto kao prije: ručni iznos kuhinje, sve na šank.
