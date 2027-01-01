import AVFoundation
import AVKit
import Flutter
import UIKit

/// Picture-in-picture on iOS (`soplay/ios_pip`).
///
/// The in-app player draws through a Flutter texture, and neither video
/// engine it can use exposes a picture-in-picture controller — so the PiP
/// button did nothing on an iPhone. This hands the episode to a player of its
/// own: an AVPlayer on the same address with the same headers, at the same
/// second and speed, whose layer the system lifts into its window. When the
/// window closes the Flutter side is told where it got to and carries on
/// from there.
///
/// Said to Flutter: `started`, `progress` every five seconds, `failed`, and
/// `stopped {positionMs, playing, restored}`; `restored` when the viewer is
/// coming back to the app rather than closing the window.
final class NativePip: NSObject, AVPictureInPictureControllerDelegate {
  static let shared = NativePip()

  private var channel: FlutterMethodChannel?
  private var player: AVPlayer?
  private var host: UIView?
  private var controller: AVPictureInPictureController?
  private var possible: NSKeyValueObservation?
  private var broken: NSKeyValueObservation?
  private var rate: NSKeyValueObservation?
  private var ticks: Any?
  private var pending: FlutterResult?
  private var timeout: DispatchWorkItem?
  private var restored = false

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "soplay/ios_pip", binaryMessenger: messenger)
    shared.channel = channel
    channel.setMethodCallHandler { call, result in
      shared.handle(call, result: result)
    }
  }

  /// The window is up and this is the player being watched.
  var isUp: Bool { controller?.isPictureInPictureActive == true }
  var isPlaying: Bool { isUp && (player?.rate ?? 0) > 0 }

  func play() { player?.play() }

  /// From the lock screen, Control Center or headphones.
  func command(_ action: String, at positionMs: Int?, step: Double) -> Bool {
    guard let player = player else { return false }
    func jump(_ seconds: Double) {
      // Every other seek in the app is sample-exact, and `tell()` publishes
      // where this one landed to the now-playing tile — which
      // `pictureInPictureControllerDidStopPictureInPicture` then hands back to
      // Flutter as the resume point. With AVPlayer's default tolerance that
      // handback was the nearest keyframe, so expanding out of the window
      // landed seconds away from the PiP scrubber.
      var target = max(0, seconds)
      let total = CMTimeGetSeconds(player.currentItem?.duration ?? .indefinite)
      // Live and not-yet-loaded items report an indefinite or NaN duration;
      // there is nothing to clamp against then.
      if total.isFinite, total > 0 { target = min(target, total) }
      player.seek(
        to: CMTime(seconds: target, preferredTimescale: 1000),
        toleranceBefore: .zero,
        toleranceAfter: .zero
      ) { finished in
        // A seek the system cancelled because another one replaced it never
        // arrived anywhere, and reporting its position would publish a
        // playhead the player is not at.
        guard finished else { return }
        DispatchQueue.main.async { self.tell() }
      }
    }
    switch action {
    case "play": player.play()
    case "pause": player.pause()
    case "forward": jump(CMTimeGetSeconds(player.currentTime()) + step)
    case "rewind": jump(CMTimeGetSeconds(player.currentTime()) - step)
    case "seek": jump(Double(positionMs ?? 0) / 1000)
    default: return false
    }
    return true
  }

  private func tell() {
    guard isUp, let player = player else { return }
    NativePlayerSystem.shared.floating(positionMs: positionMs(), rate: player.rate)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isSupported":
      result(AVPictureInPictureController.isPictureInPictureSupported())
    case "start":
      let args = call.arguments as? [String: Any] ?? [:]
      DispatchQueue.main.async { self.start(args, result: result) }
    case "stop":
      DispatchQueue.main.async {
        // The app asking for its picture back is a return to it.
        self.restored = true
        self.controller?.stopPictureInPicture()
        result(self.controller != nil)
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func start(_ args: [String: Any], result: @escaping FlutterResult) {
    guard AVPictureInPictureController.isPictureInPictureSupported(),
          let raw = args["url"] as? String,
          // A download is a bare path.
          let url = raw.hasPrefix("/") ? URL(fileURLWithPath: raw) : URL(string: raw)
    else {
      result(false)
      return
    }
    finishPending(false)
    teardown()
    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    try? AVAudioSession.sharedInstance().setActive(true)

    let headers = args["headers"] as? [String: String] ?? [:]
    let asset = AVURLAsset(
      url: url,
      options: headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": headers]
    )
    let player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
    let position = (args["positionMs"] as? NSNumber)?.doubleValue ?? 0
    let rate = (args["rate"] as? NSNumber)?.floatValue ?? 1

    // The layer has to be in a window for the system to take it. It goes
    // under the Flutter view, not into it: a view's subviews draw over its
    // own picture, and the video would cover the whole app.
    guard let window = UIApplication.shared.connectedScenes
      .compactMap({ ($0 as? UIWindowScene)?.windows.first(where: { $0.isKeyWindow }) })
      .first
    else {
      result(false)
      return
    }
    let host = UIView(frame: window.bounds)
    host.isUserInteractionEnabled = false
    host.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    let layer = AVPlayerLayer(player: player)
    layer.frame = host.bounds
    layer.videoGravity = .resizeAspect
    host.layer.addSublayer(layer)
    window.insertSubview(host, at: 0)

    guard let pip = AVPictureInPictureController(playerLayer: layer) else {
      host.removeFromSuperview()
      result(false)
      return
    }
    pip.delegate = self
    if #available(iOS 14.2, *) {
      pip.canStartPictureInPictureAutomaticallyFromInline = false
    }
    self.player = player
    self.host = host
    self.controller = pip
    self.pending = result
    self.restored = false

    player.seek(
      to: CMTime(value: CMTimeValue(position), timescale: 1000),
      toleranceBefore: .zero,
      toleranceAfter: .zero
    )
    let speed = rate > 0 ? rate : 1
    // The window's own play button starts at this one, not at `rate`.
    if #available(iOS 16.0, *) { player.defaultRate = speed }
    player.playImmediately(atRate: speed)

    // Possible once the layer has a picture; started then.
    possible = pip.observe(\.isPictureInPicturePossible, options: [.initial, .new]) {
      [weak self] pip, _ in
      guard pip.isPictureInPicturePossible else { return }
      DispatchQueue.main.async {
        guard let self = self, self.controller === pip, self.possible != nil else { return }
        self.possible = nil
        pip.startPictureInPicture()
      }
    }
    // An address this player cannot open says so at once; waiting out the
    // ten seconds left the viewer looking at a still picture.
    broken = player.currentItem?.observe(\.status) { [weak self] item, _ in
      guard item.status == .failed else { return }
      DispatchQueue.main.async {
        guard let self = self, self.pending != nil, self.player?.currentItem === item
        else { return }
        self.finishPending(false)
        self.teardown()
      }
    }
    ticks = player.addPeriodicTimeObserver(
      forInterval: CMTime(value: 5, timescale: 1), queue: .main
    ) { [weak self] _ in
      guard let self = self, self.controller?.isPictureInPictureActive == true else { return }
      self.channel?.invokeMethod("progress", arguments: ["positionMs": self.positionMs()])
    }
    self.rate = player.observe(\.rate) { [weak self] _, _ in
      DispatchQueue.main.async { self?.tell() }
    }
    let giveUp = DispatchWorkItem { [weak self] in
      guard let self = self, self.pending != nil else { return }
      self.finishPending(false)
      self.teardown()
    }
    timeout = giveUp
    DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: giveUp)
  }

  private func finishPending(_ ok: Bool) {
    timeout?.cancel()
    timeout = nil
    pending?(ok)
    pending = nil
  }

  private func positionMs() -> Int {
    guard let t = player?.currentTime(), t.isValid, t.isNumeric else { return 0 }
    return Int(CMTimeGetSeconds(t) * 1000)
  }

  private func teardown() {
    possible = nil
    broken = nil
    rate = nil
    if let ticks = ticks { player?.removeTimeObserver(ticks) }
    ticks = nil
    player?.pause()
    player = nil
    controller = nil
    host?.removeFromSuperview()
    host = nil
  }

  // MARK: AVPictureInPictureControllerDelegate

  func pictureInPictureControllerDidStartPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    finishPending(true)
    channel?.invokeMethod("started", arguments: nil)
    tell()
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    failedToStartPictureInPictureWithError error: Error
  ) {
    finishPending(false)
    channel?.invokeMethod("failed", arguments: error.localizedDescription)
    teardown()
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler:
      @escaping (Bool) -> Void
  ) {
    restored = true
    completionHandler(true)
  }

  func pictureInPictureControllerDidStopPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    let playing = (player?.rate ?? 0) > 0
    channel?.invokeMethod("stopped", arguments: [
      "positionMs": positionMs(),
      "playing": playing,
      "restored": restored,
    ])
    teardown()
  }
}
