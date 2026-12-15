import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    excludeDatabaseFromBackup()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// Lokalna baza ne ide u iCloud kopiju ni na novi iPhone. Nosi oznaku uređaja i otvorenu
  /// smjenu, pa bi kopija na drugom iPhoneu vodila istu smjenu sa dva mjesta.
  /// Folder se zove kao `iosDbFolder` u lib/data/db.dart; oznaka važi i za sve u njemu.
  private func excludeDatabaseFromBackup() {
    let fileManager = FileManager.default
    guard let support = fileManager.urls(
      for: .applicationSupportDirectory, in: .userDomainMask
    ).first else { return }
    var folder = support.appendingPathComponent("baza", isDirectory: true)
    do {
      try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try folder.setResourceValues(values)
    } catch {
      NSLog("Šanko: baza nije isključena iz iCloud kopije: \(error)")
    }
  }
}
