import WidgetKit
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    let bridge = FlutterMethodChannel(name: "com.maxkendall.cadence/widgets", binaryMessenger: messenger)
    let defaults = UserDefaults(suiteName: "group.com.maxkendall.cadence") ?? .standard
    bridge.setMethodCallHandler { call, result in
      switch call.method {
      case "read":
        result(defaults.string(forKey: "journal"))
      case "write":
        defaults.set(call.arguments as? String, forKey: "journal")
        WidgetCenter.shared.reloadAllTimelines()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
