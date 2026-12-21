import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    keepChatsOutOfBackups()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "FileReader") {
      FileReader.register(with: registrar.messenger())
      Voice.register(with: registrar.messenger())
      Background.register(with: registrar.messenger())
    }
  }

  /// Chats stay on the phone, as on Android, so they are left out of iCloud backups.
  private func keepChatsOutOfBackups() {
    guard
      var documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    else { return }
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? documents.setResourceValues(values)
  }
}

/// Asks for the short time iPhones allow, so a reply can end after the user leaves the app.
enum Background {
  private static var task = UIBackgroundTaskIdentifier.invalid

  static func register(with messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "open_spark/background", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        switch call.method {
        case "start" where task == .invalid:
          task = UIApplication.shared.beginBackgroundTask(expirationHandler: end)
        case "end":
          end()
        default:
          break  // Notifications are only for Android, where replies run much longer.
        }
        result(nil)
      }
  }

  private static func end() {
    guard task != .invalid else { return }
    UIApplication.shared.endBackgroundTask(task)
    task = .invalid
  }
}
