import Flutter
import UIKit

/// What the app's icon offers when it is held down. The rows come from Dart,
/// which also hears what was chosen; a choice that started the app waits here
/// until Dart asks.
enum IconActions {
  private static let symbols = [
    "resume": "play.fill",
    "search": "magnifyingglass",
    "downloads": "arrow.down.circle",
  ]
  private static var channel: FlutterMethodChannel?
  private static var listening = false
  private static var waiting: String?

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "sozo/home_widget", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "setIconActions":
        let rows = call.arguments as? [[String: String]] ?? []
        UIApplication.shared.shortcutItems = rows.compactMap { row in
          guard let id = row["id"], let label = row["label"], let symbol = symbols[id] else {
            return nil
          }
          return UIApplicationShortcutItem(
            type: id,
            localizedTitle: label,
            localizedSubtitle: nil,
            icon: UIApplicationShortcutIcon(systemImageName: symbol))
        }
        result(true)
      case "takeLaunchAction":
        listening = true
        result(waiting.map { ["action": $0] })
        waiting = nil
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
  }

  @discardableResult
  static func chosen(_ item: UIApplicationShortcutItem?) -> Bool {
    guard let id = item?.type, symbols[id] != nil else { return false }
    if listening {
      channel?.invokeMethod("action", arguments: ["action": id])
    } else {
      waiting = id
    }
    return true
  }
}
