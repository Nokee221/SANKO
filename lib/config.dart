/// Supabase projekat. Objavljeni ključ je javan; pristup podacima čuvaju pravila u bazi.
///
/// Obična izgradnja ide na produkcijsku bazu. Razvoj i testiranje idu na DEV bazu:
///   flutter run --dart-define=SANKO_DB=dev
/// Tada aplikacija ima traku „DEV BAZA” i svoje lokalne podatke, odvojene od produkcije.
const isDevDb = String.fromEnvironment('SANKO_DB') == 'dev';

const _prodUrl = 'https://nqbxlcxybkydhiiqnuqf.supabase.co';
const _prodKey = 'sb_publishable_sDb6gjglR1bADxV5ITOYNg_dCoQt4AW';

// ŠANKO_DEV: upisati adresu i objavljeni (publishable) ključ DEV projekta.
const _devUrl = 'https://jobfjsfmpjzrakkoptis.supabase.co';
const _devKey = 'sb_publishable_J8xrar4IIeDDjIwpX82hwA_a0SMB4X-';

const supabaseUrl = isDevDb ? _devUrl : _prodUrl;
const supabaseKey = isDevDb ? _devKey : _prodKey;

/// Naziv lokalne baze na uređaju, da DEV i produkcija ne dijele podatke.
const localDbName = isDevDb ? 'sanko_dev.db' : 'sanko.db';
