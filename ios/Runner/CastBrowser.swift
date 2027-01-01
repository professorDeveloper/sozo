import Flutter
import Foundation

/// Finds Chromecast devices for the Dart side (`soplay/cast_browser`).
///
/// The Dart search sends multicast packets itself, which iOS refuses without an
/// entitlement Apple grants on request: on a phone it found nothing and gave no
/// error. Bonjour needs only the service type named in Info.plist.
///
/// Each resolved device is sent as `{name, host, port, txt}`, for as long as the
/// Dart side listens.
final class CastBrowser: NSObject, FlutterStreamHandler, NetServiceBrowserDelegate,
  NetServiceDelegate
{
  private static let shared = CastBrowser()

  private var browser: NetServiceBrowser?
  private var found: [NetService] = []
  private var sink: FlutterEventSink?

  static func register(messenger: FlutterBinaryMessenger) {
    FlutterEventChannel(name: "soplay/cast_browser", binaryMessenger: messenger)
      .setStreamHandler(shared)
  }

  func onListen(withArguments arguments: Any?, eventSink: @escaping FlutterEventSink)
    -> FlutterError?
  {
    stop()
    sink = eventSink
    let browser = NetServiceBrowser()
    browser.delegate = self
    self.browser = browser
    browser.searchForServices(ofType: "_googlecast._tcp.", inDomain: "local.")
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    stop()
    return nil
  }

  private func stop() {
    sink = nil
    browser?.stop()
    browser = nil
    found.forEach { $0.stop() }
    found = []
  }

  func netServiceBrowser(
    _ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool
  ) {
    found.append(service)
    service.delegate = self
    service.resolve(withTimeout: 5)
  }

  func netServiceBrowser(
    _ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]
  ) {
    let code = errorDict[NetService.errorCode]?.intValue ?? 0
    sink?(FlutterError(code: "search_failed", message: "Bonjour error \(code)", details: nil))
  }

  func netServiceDidResolveAddress(_ sender: NetService) {
    guard let host = (sender.addresses ?? []).lazy.compactMap(Self.ipv4).first else { return }
    let txt = NetService.dictionary(fromTXTRecord: sender.txtRecordData() ?? Data())
    sink?([
      "name": sender.name,
      "host": host,
      "port": sender.port,
      "txt": txt.compactMapValues { String(data: $0, encoding: .utf8) },
    ])
    sender.stop()
  }

  private static func ipv4(_ address: Data) -> String? {
    address.withUnsafeBytes { raw -> String? in
      guard let base = raw.baseAddress, raw.count >= MemoryLayout<sockaddr_in>.size,
        base.assumingMemoryBound(to: sockaddr.self).pointee.sa_family == UInt8(AF_INET)
      else { return nil }
      var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
      let ok = getnameinfo(
        base.assumingMemoryBound(to: sockaddr.self), socklen_t(raw.count),
        &name, socklen_t(name.count), nil, 0, NI_NUMERICHOST)
      return ok == 0 ? String(cString: name) : nil
    }
  }
}
