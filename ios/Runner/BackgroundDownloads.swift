import Flutter
import UIKit

/// Fetches what is left of the downloads while the app cannot
/// (`soplay/background_downloads`).
///
/// Dart hands over a list of files when the app is left and takes it back on
/// return. In between two background URLSessions carry on with the phone
/// locked and the app suspended or closed by the system. Each file lands under
/// the name Dart gave it, never the final one: Dart checks it and puts it in
/// place.
final class BackgroundDownloads: NSObject {
  static let shared = BackgroundDownloads()

  private struct File: Codable {
    let url: String
    /// Below the app's own folder, which moves with an update.
    let path: String
    let headers: [String: String]
    let from: Int64?
    let length: Int64?
    var tries = 0
  }

  private struct Download: Codable {
    let id: String
    /// New each time it is handed over, so a late answer to an old request is
    /// not taken for one to a new.
    let key: String
    let wifiOnly: Bool
    let oneByOne: Bool
    let expectedBytes: Int64
    var files: [File]
    var lost: Set<Int> = []
  }

  /// Transfers given to the system at once: an episode with its sound. Those
  /// added later, from the background, are delayed more each time; thousands
  /// of them slow everything down.
  private static let atOnce = 500
  private static let tries = 3
  private static let spareBytes: Int64 = 300 * 1024 * 1024
  /// The link is no good any more, for this file or any other of the download.
  private static let refusals: Set<Int> = [401, 403, 404, 410, 416, 451]
  /// URLSession sets these itself.
  private static let reserved: Set<String> = [
    "host", "connection", "content-length", "transfer-encoding", "range", "accept-encoding",
  ]
  private static let prefix = "\(Bundle.main.bundleIdentifier ?? "sozo").downloads."

  /// Everything below is touched on this queue only, `channel` on the main one.
  private let work = DispatchQueue(label: "soplay.background_downloads")
  private lazy var many = session("many", connections: 4)
  private lazy var single = session("single", connections: 1)

  private var downloads: [Download] = []
  /// By `<key>/<index>`, which is also what a task is described as.
  private var tasks: [String: URLSessionDownloadTask] = [:]
  private var fetched: Set<String> = []
  private var waiting: [String] = []
  /// The files of a download that are still to come, by its key.
  private var open: [String: Set<Int>] = [:]

  private var restored = false
  private var onRestored: [() -> Void] = []
  /// False while Dart has the downloads: nothing new is started then.
  private var carrying = false
  private var unsaved = false
  private var stopping: [(names: Set<String>, done: () -> Void)] = []
  private var completions: [String: () -> Void] = [:]
  private var channel: FlutterMethodChannel?

  // MARK: - Dart

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "soplay/background_downloads", binaryMessenger: messenger)
    shared.channel = channel
    channel.setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "isAway":
        result(UIApplication.shared.applicationState == .background)
      case "start":
        stayAwake(for: 20) { done in
          shared.onWork {
            let started = shared.start(args)
            DispatchQueue.main.async {
              result(started)
              done()
            }
          }
        }
      case "take":
        shared.onWork {
          shared.take(finishedOnly: args["finishedOnly"] as? Bool ?? false) { taken in
            DispatchQueue.main.async { result(taken) }
          }
        }
      case "cancel", "cancelAll":
        let id = args["id"] as? String
        shared.onWork {
          shared.drop(Set(shared.downloads.filter { id == nil || $0.id == id }.map(\.key)))
          DispatchQueue.main.async { result(nil) }
        }
      case "freeBytes":
        // Counting what the system could clear away takes it a moment.
        DispatchQueue.global(qos: .userInitiated).async {
          let free = shared.freeBytes()
          DispatchQueue.main.async { result(free) }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    // Early, so that what finished while the app was closed is in place by the
    // time Dart asks.
    shared.onWork {}
  }

  private func start(_ args: [String: Any]) -> Bool {
    guard let id = args["id"] as? String, let list = args["files"] as? [[String: Any]] else {
      return false
    }
    let home = NSHomeDirectory() + "/"
    let files: [File] = list.compactMap { file in
      guard let url = file["url"] as? String, URL(string: url) != nil,
        let path = file["path"] as? String, path.hasPrefix(home)
      else { return nil }
      return File(
        url: url,
        path: String(path.dropFirst(home.count)),
        headers: file["headers"] as? [String: String] ?? [:],
        from: (file["from"] as? NSNumber)?.int64Value,
        length: (file["length"] as? NSNumber)?.int64Value)
    }
    guard !files.isEmpty, files.count == list.count else { return false }

    let expected = (args["expectedBytes"] as? NSNumber)?.int64Value ?? 0
    let promised = downloads.reduce(Int64(0)) {
      $0 + $1.expectedBytes / Int64($1.files.count) * Int64(open[$1.key]?.count ?? 0)
    }
    guard (freeBytes() ?? .max) - promised - expected > Self.spareBytes else { return false }

    drop(Set(downloads.filter { $0.id == id }.map(\.key)))
    let download = Download(
      id: id,
      key: UUID().uuidString,
      wifiOnly: args["wifiOnly"] as? Bool ?? false,
      oneByOne: args["oneByOne"] as? Bool ?? false,
      expectedBytes: expected,
      files: files)
    downloads.append(download)
    open[download.key] = Set(files.indices)
    waiting += files.indices.map { "\(download.key)/\($0)" }
    carrying = true
    save()
    feed(toTheFull: true)
    return true
  }

  private func take(finishedOnly: Bool, _ reply: @escaping ([String: Any]) -> Void) {
    let taken = downloads.filter { !finishedOnly || open[$0.key]?.isEmpty ?? true }
    let keys = Set(taken.map(\.key))
    if !finishedOnly { carrying = false }

    var names: Set<String> = []
    for (name, task) in tasks where keys.contains(key(of: name)) {
      names.insert(name)
      // One that has all its bytes is about to be delivered.
      let all = task.countOfBytesExpectedToReceive
      if all <= 0 || task.countOfBytesReceived < all { task.cancel() }
    }
    whenStopped(names) { [self] in
      let done = taken.filter { download in
        download.files.indices.allSatisfy { fetched.contains("\(download.key)/\($0)") }
      }.map(\.id)
      drop(keys)
      reply([
        "done": done,
        "left": taken.map(\.id).filter { !done.contains($0) },
        "kept": Dictionary(
          uniqueKeysWithValues: downloads.map { ($0.id, open[$0.key]?.count ?? 0) }),
      ])
    }
  }

  /// Runs [done] once every one of [names] has given its last answer, or soon
  /// enough without it.
  private func whenStopped(_ names: Set<String>, _ done: @escaping () -> Void) {
    if names.isEmpty { return done() }
    var called = false
    let once = {
      guard !called else { return }
      called = true
      done()
    }
    stopping.append((names, once))
    work.asyncAfter(deadline: .now() + 3, execute: once)
  }

  private func drop(_ keys: Set<String>) {
    guard !keys.isEmpty else { return }
    for (name, task) in tasks where keys.contains(key(of: name)) { task.cancel() }
    downloads.removeAll { keys.contains($0.key) }
    fetched = fetched.filter { !keys.contains(key(of: $0)) }
    waiting.removeAll { keys.contains(key(of: $0)) }
    keys.forEach { open[$0] = nil }
    save()
  }

  // MARK: - The system

  /// The app was woken, or started, because a session has something to say.
  /// False when the session is not one of these.
  func handleEvents(of identifier: String, completion: @escaping () -> Void) -> Bool {
    guard identifier.hasPrefix(Self.prefix) else { return false }
    let away = UIApplication.shared.applicationState == .background
    work.async { [self] in
      completions[identifier] = completion
      if away { carrying = true }
      _ = (many, single)
      restore { self.feed() }
    }
    return true
  }

  private func session(_ name: String, connections: Int) -> URLSession {
    let config = URLSessionConfiguration.background(withIdentifier: Self.prefix + name)
    config.sessionSendsLaunchEvents = true
    config.httpMaximumConnectionsPerHost = connections
    // The Cookie header a source asked for is sent as it is.
    config.httpShouldSetCookies = false
    config.httpCookieStorage = nil
    config.urlCache = nil
    config.timeoutIntervalForResource = 2 * 24 * 60 * 60
    let callbacks = OperationQueue()
    callbacks.maxConcurrentOperationCount = 1
    callbacks.underlyingQueue = work
    return URLSession(configuration: config, delegate: self, delegateQueue: callbacks)
  }

  private func onWork(_ then: @escaping () -> Void) {
    work.async { [self] in
      // Nothing was handed over: the sessions are not worth opening yet.
      if !restored, onRestored.isEmpty, !FileManager.default.fileExists(atPath: Self.plan.path) {
        restored = true
      }
      restore(then)
    }
  }

  private func restore(_ then: @escaping () -> Void) {
    if restored { return then() }
    onRestored.append(then)
    guard onRestored.count == 1 else { return }

    let saved = (try? Data(contentsOf: Self.plan)) ?? Data()
    downloads = (try? JSONDecoder().decode([Download].self, from: saved)) ?? []
    many.getAllTasks { [self] first in
      single.getAllTasks { [self] second in
        work.async { [self] in resume(first + second) }
      }
    }
  }

  private func resume(_ running: [URLSessionTask]) {
    for task in running {
      if let task = task as? URLSessionDownloadTask, let name = task.taskDescription,
        find(name) != nil
      {
        tasks[name] = task
      } else {
        task.cancel()
      }
    }
    for download in downloads {
      var left: Set<Int> = []
      for (index, file) in download.files.enumerated() where !download.lost.contains(index) {
        let name = "\(download.key)/\(index)"
        if FileManager.default.fileExists(atPath: location(of: file).path) {
          fetched.insert(name)
        } else {
          left.insert(index)
          if tasks[name] == nil { waiting.append(name) }
        }
      }
      open[download.key] = left
    }
    restored = true
    let then = onRestored
    onRestored = []
    then.forEach { $0() }
  }

  private func feed(toTheFull: Bool = false) {
    guard restored, carrying, !waiting.isEmpty,
      tasks.count <= (toTheFull ? Self.atOnce : Self.atOnce / 2),
      (freeBytes() ?? .max) > Self.spareBytes
    else { return }
    let next = waiting.prefix(Self.atOnce - tasks.count)
    waiting.removeFirst(next.count)
    for name in next {
      guard let (d, f) = find(name), let request = request(for: name) else { continue }
      let file = downloads[d].files[f]
      let task = (downloads[d].oneByOne ? single : many).downloadTask(with: request)
      task.taskDescription = name
      task.countOfBytesClientExpectsToReceive =
        file.length ?? NSURLSessionTransferSizeUnknown
      if file.tries > 0 {
        task.earliestBeginDate = Date(timeIntervalSinceNow: 30 * Double(file.tries))
      }
      tasks[name] = task
      task.resume()
    }
  }

  private func request(for name: String) -> URLRequest? {
    guard let (d, f) = find(name), let url = URL(string: downloads[d].files[f].url) else {
      return nil
    }
    let file = downloads[d].files[f]
    var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
    request.httpShouldHandleCookies = false
    request.allowsCellularAccess = !downloads[d].wifiOnly
    for (header, value) in file.headers where !Self.reserved.contains(header.lowercased()) {
      request.setValue(value, forHTTPHeaderField: header)
    }
    // Compressed, the bytes on disk would not be the bytes asked for.
    request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
    if let from = file.from, let length = file.length {
      request.setValue("bytes=\(from)-\(from + length - 1)", forHTTPHeaderField: "Range")
    }
    return request
  }

  // MARK: - Files

  private func key(of name: String) -> String {
    String(name.prefix { $0 != "/" })
  }

  private func find(_ name: String) -> (Int, Int)? {
    let key = key(of: name)
    guard let d = downloads.firstIndex(where: { $0.key == key }),
      let f = Int(name.dropFirst(key.count + 1)), downloads[d].files.indices.contains(f)
    else { return nil }
    return (d, f)
  }

  private func location(of file: File) -> URL {
    URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(file.path)
  }

  /// Nil when the system does not say.
  private func freeBytes() -> Int64? {
    let home = URL(fileURLWithPath: NSHomeDirectory())
    let values = try? home.resourceValues(forKeys: [
      .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey,
    ])
    return [
      values?.volumeAvailableCapacityForImportantUsage,
      values?.volumeAvailableCapacity.map { Int64($0) },
    ].compactMap { $0 }.max()
  }

  private static let plan: URL = {
    let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return folder.appendingPathComponent("background_downloads.json")
  }()

  private func save() {
    unsaved = false
    var plan = Self.plan
    guard !downloads.isEmpty else {
      try? FileManager.default.removeItem(at: plan)
      return
    }
    do {
      try FileManager.default.createDirectory(
        at: plan.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(downloads).write(
        to: plan, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try plan.setResourceValues(values)
    } catch {
      NSLog("[downloads] hand-over not saved: \(error)")
    }
  }

  // MARK: - What became of a file

  private func answers(_ file: File, _ response: URLResponse?, at location: URL) -> Bool {
    guard let status = (response as? HTTPURLResponse)?.statusCode,
      let size = try? location.resourceValues(forKeys: [.fileSizeKey]).fileSize
    else { return false }
    if let length = file.length { return status == 206 && size == length }
    return (200..<300).contains(status) && size > 0
  }

  private func failed(_ name: String, _ task: URLSessionTask, _ error: Error?) {
    guard let (d, f) = find(name), !downloads[d].lost.contains(f) else { return }
    if (error as? URLError)?.code == .cancelled, !carrying {
      waiting.append(name)
      return
    }
    let status = (task.response as? HTTPURLResponse)?.statusCode ?? 0
    if error == nil, Self.refusals.contains(status) || ignoresRange(task, name) {
      giveUp(downloads[d].key)
      return
    }
    unsaved = true
    downloads[d].files[f].tries += 1
    if downloads[d].files[f].tries < Self.tries {
      waiting.append(name)
    } else {
      downloads[d].lost.insert(f)
      settled(name)
    }
  }

  /// The whole file is on its way in answer to a request for a slice, as it
  /// would be for every other slice.
  private func ignoresRange(_ task: URLSessionTask, _ name: String) -> Bool {
    guard let (d, f) = find(name), downloads[d].files[f].from != nil else { return false }
    return (task.response as? HTTPURLResponse)?.statusCode == 200
  }

  /// Leaves the rest of a download to Dart, which will find out why.
  private func giveUp(_ key: String) {
    guard let d = downloads.firstIndex(where: { $0.key == key }), open[key]?.isEmpty == false
    else { return }
    for index in downloads[d].files.indices where !fetched.contains("\(key)/\(index)") {
      downloads[d].lost.insert(index)
      tasks["\(key)/\(index)"]?.cancel()
    }
    waiting.removeAll { self.key(of: $0) == key }
    unsaved = true
    open[key] = []
    tellDart()
  }

  private func settled(_ name: String) {
    guard let (d, f) = find(name), open[downloads[d].key]?.remove(f) != nil else { return }
    if open[downloads[d].key]?.isEmpty == true { tellDart() }
  }

  /// A download has nothing left to fetch. Dart is told if it is still there,
  /// and given time to finish it and hand over the next.
  private func tellDart(then: @escaping () -> Void = {}) {
    let over = carrying && open.values.contains(where: \.isEmpty)
    DispatchQueue.main.async { [self] in
      guard over, let channel = channel else { return then() }
      stayAwake(for: 25, then: then) { done in
        channel.invokeMethod("finished", arguments: nil) { _ in done() }
      }
    }
  }
}

extension BackgroundDownloads: URLSessionDownloadDelegate {
  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask,
    didFinishDownloadingTo location: URL
  ) {
    guard let name = downloadTask.taskDescription, let (d, f) = find(name),
      answers(downloads[d].files[f], downloadTask.response, at: location)
    else { return }
    let place = self.location(of: downloads[d].files[f])
    do {
      try? FileManager.default.removeItem(at: place)
      try FileManager.default.moveItem(at: location, to: place)
      // Written while the phone is locked, and read then by the player.
      try FileManager.default.setAttributes(
        [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
        ofItemAtPath: place.path)
      fetched.insert(name)
    } catch {
      NSLog("[downloads] could not keep \(place.lastPathComponent): \(error)")
    }
  }

  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
  ) {
    guard let name = downloadTask.taskDescription, ignoresRange(downloadTask, name) else { return }
    giveUp(key(of: name))
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    guard let name = task.taskDescription else { return }
    if !restored { tasks[name] = task as? URLSessionDownloadTask }
    restore { self.ended(name, task, error) }
  }

  private func ended(_ name: String, _ task: URLSessionTask, _ error: Error?) {
    tasks[name] = nil
    if fetched.contains(name) {
      settled(name)
    } else {
      failed(name, task, error)
    }
    for index in stopping.indices { stopping[index].names.remove(name) }
    let stopped = stopping.filter(\.names.isEmpty)
    stopping.removeAll(where: \.names.isEmpty)
    stopped.forEach { $0.done() }
    feed()
  }

  func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
    let identifier = session.configuration.identifier ?? ""
    restore { [self] in
      if unsaved { save() }
      feed()
      let completion = completions.removeValue(forKey: identifier)
      tellDart { completion?() }
    }
  }
}

/// Keeps the app from being suspended until [job] says it is done, for
/// [seconds] at most, and then runs [then]. On the main thread.
func stayAwake(
  for seconds: Double, then: @escaping () -> Void = {}, _ job: (@escaping () -> Void) -> Void
) {
  var id = UIBackgroundTaskIdentifier.invalid
  var over = false
  let end = {
    guard !over else { return }
    over = true
    then()
    if id != .invalid { UIApplication.shared.endBackgroundTask(id) }
  }
  id = UIApplication.shared.beginBackgroundTask(withName: "downloads", expirationHandler: end)
  DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: end)
  job(end)
}
