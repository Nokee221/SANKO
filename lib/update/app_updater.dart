import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../verzija.dart';

/// Izdanje objavljeno na serveru (`app_release`).
class AppRelease {
  const AppRelease({
    required this.version,
    required this.url,
    required this.sha256,
    this.minVersion,
    this.notes = '',
  });

  factory AppRelease.fromJson(Map<String, dynamic> json) => AppRelease(
    version: json['version'] as String,
    minVersion: json['min_version'] as String?,
    url: Uri.parse(json['url'] as String),
    sha256: (json['sha256'] as String).toLowerCase(),
    notes: json['notes'] as String? ?? '',
  );

  final String version;

  /// Starije verzije od ove ne mogu dalje bez ažuriranja; null kad se samo nudi.
  final String? minVersion;
  final Uri url;
  final String sha256;
  final String notes;
}

/// Poredi „1.10.0” i „1.9.2” po brojevima, ne kao tekst.
int compareVersions(String a, String b) {
  final x = a.split('.').map(int.parse).toList();
  final y = b.split('.').map(int.parse).toList();
  for (var i = 0; i < 3; i++) {
    final diff = x[i].compareTo(y[i]);
    if (diff != 0) return diff;
  }
  return 0;
}

typedef ReleaseFetcher = Future<AppRelease?> Function();
typedef Downloader = Future<void> Function(Uri url, File target);
typedef InstallerLauncher = Future<void> Function(File installer);

/// Ažuriranje aplikacije na računaru: pita server za zadnju verziju, u pozadini skine
/// instaler i ponudi ga tek kad je provjeren i kad na ovom računaru nema otvorene smjene.
///
/// Sve što ne uspije (nema mreže, pogrešan fajl) samo se ponovi pri sljedećoj provjeri;
/// rad u aplikaciji zbog toga nikad ne staje.
class AppUpdater extends ChangeNotifier {
  AppUpdater({
    required ReleaseFetcher fetch,
    required Future<bool> Function() shiftOpen,
    required Directory directory,
    Listenable? changes,
    Downloader download = downloadFile,
    InstallerLauncher launch = launchInstaller,
    this.current = appVersion,
  }) : _fetch = fetch,
       _shiftOpen = shiftOpen,
       _directory = directory,
       _changes = changes,
       _download = download,
       _launch = launch;

  static const interval = Duration(hours: 4);

  final ReleaseFetcher _fetch;
  final Future<bool> Function() _shiftOpen;
  final Directory _directory;

  /// Javlja kad se smjena otvori ili zaključi.
  final Listenable? _changes;
  final Downloader _download;
  final InstallerLauncher _launch;
  final String current;

  Timer? _timer;
  bool _checking = false;
  bool _disposed = false;
  AppRelease? _ready;
  File? _installer;
  bool _busy = true;
  bool _postponed = false;
  bool _installing = false;
  String? _error;

  /// Skinuta i provjerena novija verzija koja se sada može ponuditi; inače null.
  AppRelease? get offer => _busy || (_postponed && !required) ? null : _ready;

  /// Server više ne podržava ovu verziju.
  bool get required {
    final min = _ready?.minVersion;
    return min != null && compareVersions(current, min) < 0;
  }

  bool get installing => _installing;
  String? get error => _error;

  void start() {
    _changes?.addListener(_refreshBusy);
    _timer = Timer.periodic(interval, (_) => check());
    unawaited(check());
  }

  @override
  void dispose() {
    _disposed = true;
    _changes?.removeListener(_refreshBusy);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> check() async {
    if (_checking || _installing) return;
    _checking = true;
    try {
      final release = await _fetch();
      _postponed = false;
      if (release == null || compareVersions(release.version, current) <= 0) {
        // Nema novije, ili je izdanje u međuvremenu povučeno.
        _ready = null;
        _installer = null;
        await _clearOld();
      } else {
        final file = await _prepare(release);
        _ready = release;
        _installer = file;
      }
      await _refreshBusy();
    } catch (e) {
      debugPrint('Provjera nove verzije nije uspjela: $e');
    } finally {
      _checking = false;
    }
  }

  /// Nudi se opet pri sljedećoj provjeri ili sljedećem pokretanju.
  void postpone() {
    _postponed = true;
    _notify();
  }

  /// Pokreće instaler, koji zatvori aplikaciju, zamijeni je i ponovo otvori.
  Future<void> install() async {
    final release = _ready;
    final file = _installer;
    if (release == null || file == null || _installing) return;
    await _refreshBusy();
    if (_busy) return;
    _installing = true;
    _error = null;
    _notify();
    try {
      // Fajl je mogao stajati na disku satima; provjerava se opet, neposredno prije pokretanja.
      if (!await _matches(file, release.sha256)) {
        throw const FileSystemException('Instaler je promijenjen');
      }
      await _launch(file);
    } catch (e) {
      debugPrint('Ažuriranje nije uspjelo: $e');
      _installing = false;
      _error = 'Ažuriranje nije uspjelo. Pokušajte ponovo.';
      _notify();
      // Ako fajl više ne valja, skida se ponovo.
      await check();
    }
  }

  Future<File> _prepare(AppRelease release) async {
    if (release.url.scheme != 'https') {
      throw FormatException('Adresa instalera nije https: ${release.url}');
    }
    final file = File(
      p.join(_directory.path, 'SankoSetup-${release.version}.exe'),
    );
    if (await _matches(file, release.sha256)) return file;

    await _directory.create(recursive: true);
    await _clearOld();
    final partial = File('${file.path}.part');
    await _download(release.url, partial);
    if (!await _matches(partial, release.sha256)) {
      await partial.delete();
      throw const FileSystemException(
        'Skinuti instaler nema očekivani SHA-256',
      );
    }
    return partial.rename(file.path);
  }

  Future<bool> _matches(File file, String expected) async {
    if (!await file.exists()) return false;
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString() == expected;
  }

  /// Stari instaleri se ne gomilaju na disku.
  Future<void> _clearOld() async {
    if (!await _directory.exists()) return;
    await for (final entry in _directory.list()) {
      if (entry is File) await entry.delete();
    }
  }

  Future<void> _refreshBusy() async {
    _busy = await _shiftOpen();
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }
}

/// Da li je ova kopija instalirana instalerom. Folder iz `flutter run` ili raspakovan
/// ručno se ne ažurira, jer bi se instalirala druga kopija pored njega.
bool get isInstalledCopy =>
    Platform.isWindows &&
    File(
      p.join(p.dirname(Platform.resolvedExecutable), 'unins000.exe'),
    ).existsSync();

Future<void> downloadFile(Uri url, File target) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    final response = await (await client.getUrl(url)).close();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('Odgovor ${response.statusCode}', uri: url);
    }
    await response.timeout(const Duration(minutes: 1)).pipe(target.openWrite());
  } finally {
    client.close(force: true);
  }
}

/// /SILENT pokaže samo napredak, bez pitanja; [Run] u instaleru opet otvori aplikaciju.
Future<void> launchInstaller(File installer) async {
  await Process.start(installer.path, const [
    '/SP-',
    '/SILENT',
    '/SUPPRESSMSGBOXES',
    '/NORESTART',
    '/CLOSEAPPLICATIONS',
  ], mode: ProcessStartMode.detached);
  exit(0);
}
