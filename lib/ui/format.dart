import '../data/models.dart';

const _weekdays = [
  'ponedjeljak',
  'utorak',
  'srijeda',
  'četvrtak',
  'petak',
  'subota',
  'nedjelja',
];

/// Feninzi u zapis "1.010,00".
String fmtMoney(int amount) {
  final negative = amount < 0;
  final abs = amount.abs();
  final whole = (abs ~/ 100).toString();
  final grouped = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) grouped.write('.');
    grouped.write(whole[i]);
  }
  return '${negative ? '-' : ''}$grouped,${(abs % 100).toString().padLeft(2, '0')}';
}

String fmtKm(int amount) => '${fmtMoney(amount)} KM';

/// Grami sa tačkom za hiljade: 145.000 g.
String fmtGrams(int grams) {
  final digits = grams.abs().toString();
  final out = StringBuffer(grams < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write('.');
    out.write(digits[i]);
  }
  return '$out g';
}

/// Mililitri kao litri bez suvišnih nula: 30 → "0,03", 700 → "0,7", 12500 → "12,5".
String litersText(int ml) {
  final whole = (ml.abs() ~/ 1000).toString();
  final grouped = StringBuffer(ml < 0 ? '-' : '');
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) grouped.write('.');
    grouped.write(whole[i]);
  }
  final frac = (ml.abs() % 1000)
      .toString()
      .padLeft(3, '0')
      .replaceAll(RegExp(r'0+$'), '');
  return frac.isEmpty ? '$grouped' : '$grouped,$frac';
}

/// Mililitri u litrima: "8,4 l".
String fmtLiters(int ml) => '${litersText(ml)} l';

/// Zaliha artikla po porciji u njegovoj jedinici: "145.000 g" ili "8,4 l".
String fmtQty(int qty, ItemUnit unit) => switch (unit) {
  ItemUnit.ml => fmtLiters(qty),
  ItemUnit.g => fmtGrams(qty),
  ItemUnit.kom => '$qty kom',
};

/// Jedna porcija: "20 g" ili "0,03 l".
String fmtPortion(int portion, ItemUnit unit) => switch (unit) {
  ItemUnit.ml => fmtLiters(portion),
  ItemUnit.g => '$portion g',
  ItemUnit.kom => '$portion kom',
};

/// Čita litre ("0,03", "0.7", "1", "12,5") kao mililitre; null ako nije ispravno
/// ili ima više od tri decimale.
int? parseLiters(String input) {
  final text = input.replaceAll(RegExp(r'\s'), '');
  final match = RegExp(r'^(\d+)(?:[.,](\d{1,3}))?$').firstMatch(text);
  if (match == null) return null;
  final frac = (match.group(2) ?? '').padRight(3, '0');
  return int.parse(match.group(1)!) * 1000 + int.parse(frac);
}

/// Čita "3,5", "3.50", "3" ili "1.167,50" kao feninge; null ako nije ispravan iznos.
int? parseMoney(String input) {
  var text = input.replaceAll(RegExp(r'\s'), '');
  // Tačka za hiljade, kako se iznos i ispisuje: "1.167,50" ili "1.500".
  if (RegExp(r'^\d{1,3}(\.\d{3})+(,\d{1,2})?$').hasMatch(text)) {
    text = text.replaceAll('.', '');
  }
  final match = RegExp(r'^(\d+)(?:[.,](\d{1,2}))?$').firstMatch(text);
  if (match == null) return null;
  final cents = (match.group(2) ?? '').padRight(2, '0');
  return int.parse(match.group(1)!) * 100 + int.parse(cents);
}

String fmtDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

String fmtTime(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String weekdayName(DateTime d) => _weekdays[d.weekday - 1];

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Prosjek sa jednom decimalom: "5,2".
String fmtAvg(double value) => value.toStringAsFixed(1).replaceAll('.', ',');

/// Bosanski oblik riječi uz broj: 1 dan, 2 dana, 5 dana; 21 dan, 22 dana.
String plural(int n, String one, String few, String many) {
  final lastTwo = n % 100;
  final last = n % 10;
  if (last == 1 && lastTwo != 11) return one;
  if (last >= 2 && last <= 4 && (lastTwo < 12 || lastTwo > 14)) return few;
  return many;
}

/// Ispravka kao tekst: "ostatak 35 → 30" ili "gotovina 100,00 → 120,00 KM".
String correctionText(ShiftCorrection c) {
  String value(int? v) => v == null
      ? '–'
      : c.field.isMoney
      ? fmtMoney(v)
      : '$v';
  return '${c.field.label} ${value(c.oldValue)} → ${value(c.newValue)}'
      '${c.field.isMoney ? ' KM' : ''}';
}
