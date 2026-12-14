/// Verzija aplikacije. Mora biti ista kao `version` u pubspec.yaml (bez broja iza +);
/// to provjeravaju test i tool/izdanje_windows.py.
/// SANKO_VERZIJA postavlja samo proba ažuriranja na DEV bazi.
const appVersion = String.fromEnvironment(
  'SANKO_VERZIJA',
  defaultValue: '1.1.0',
);
