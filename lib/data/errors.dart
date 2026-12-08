/// Greška koju korisnik treba vidjeti; poruka je već na bosanskom.
class SankoException implements Exception {
  SankoException(this.message, {this.code});

  final String message;

  /// Kod greške sa servera (npr. 42501 kad smjena nije radnikova); null kad nije poznat.
  final String? code;

  /// Server je odbio jer zapis ne postoji ili nije prijavljenog radnika.
  bool get notYours => code == '42501';

  @override
  String toString() => message;
}

/// Server nije dostupan; unos se nastavlja lokalno i šalje kasnije.
class OfflineException implements Exception {
  const OfflineException();
}

/// Server je odbio slanje smjene iz razloga koji telefon mora sam riješiti.
enum ShiftConflict {
  /// Smjenu je zaključio gazda; važi stanje sa servera.
  closedByAdmin('SK001'),

  /// Smjenu sada vodi drugi telefon istog radnika.
  takenOver('SK002'),

  /// Pri zaključenju fali stanje za artikal koji telefon još nema.
  missingCounts('SK003');

  const ShiftConflict(this.code);

  /// Kod greške sa servera.
  final String code;

  static ShiftConflict? fromCode(String? code) =>
      values.where((c) => c.code == code).firstOrNull;
}

class ShiftConflictException extends SankoException {
  ShiftConflictException(this.conflict, super.message)
    : super(code: conflict.code);

  final ShiftConflict conflict;
}

/// Poziv nije stigao do servera ili se odgovor izgubio; na serveru je možda ipak upisan.
class NoConnectionException extends SankoException {
  NoConnectionException(super.message);
}
