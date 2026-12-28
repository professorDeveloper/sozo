import AVFoundation
import Flutter
import ImageIO
import MediaPlayer
import UIKit

/// The player and the rest of the phone (`soplay/player_system`): what
/// Android's audio focus and `PlayerMediaSession` do, on iOS.
///
/// The lock screen, Control Center, headphones and the car see what is playing
/// and can command it; a call pauses it and its end plays it on; and when the
/// player closes, whatever it had silenced is told it may go on.
///
/// While the picture floats, the player that matters is `NativePip`'s, so
/// commands go there and its position is the one shown.
final class NativePlayerSystem: NSObject {
  static let shared = NativePlayerSystem()

  private var channel: FlutterMethodChannel?
  private var attached = false
  private var info: [String: Any] = [:]
  private var artwork: (url: String, image: MPMediaItemArtwork?)?
  private var playing = false
  private var stoppedAt = Date.distantPast
  private var floatWasPlaying = false
  private var letGo: DispatchWorkItem?
  /// Activating a session can take a tenth of a second.
  private let session = DispatchQueue(label: "soplay.audio-session", qos: .userInitiated)

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "soplay/player_system", binaryMessenger: messenger)
    shared.channel = channel
    channel.setMethodCallHandler { call, result in
      shared.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "attach":
      attach()
      result(nil)
    case "detach":
      detach()
      result(nil)
    case "requestAudioFocus":
      letGo?.cancel()
      session.async {
        let audio = AVAudioSession.sharedInstance()
        var granted = true
        do {
          try audio.setCategory(.playback, mode: .moviePlayback)
          try audio.setActive(true)
        } catch {
          granted = false
        }
        DispatchQueue.main.async { result(granted) }
      }
    case "releaseAudio":
      if !attached { release() }
      result(nil)
    case "setMetadata":
      setMetadata(args)
      result(nil)
    case "setPlaybackState":
      setState(args)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: Life

  private func attach() {
    letGo?.cancel()
    guard !attached else { return }
    attached = true
    NotificationCenter.default.addObserver(
      self, selector: #selector(interrupted(_:)),
      name: AVAudioSession.interruptionNotification, object: nil)
    let center = MPRemoteCommandCenter.shared()
    center.playCommand.addTarget { [weak self] _ in self?.command("play") ?? .commandFailed }
    center.pauseCommand.addTarget { [weak self] _ in self?.command("pause") ?? .commandFailed }
    center.togglePlayPauseCommand.addTarget { [weak self] _ in
      guard let self = self else { return .commandFailed }
      let on = NativePip.shared.isUp ? NativePip.shared.isPlaying : self.playing
      return self.command(on ? "pause" : "play")
    }
    center.skipForwardCommand.addTarget { [weak self] _ in
      self?.command("forward") ?? .commandFailed
    }
    center.skipBackwardCommand.addTarget { [weak self] _ in
      self?.command("rewind") ?? .commandFailed
    }
    center.nextTrackCommand.addTarget { [weak self] _ in self?.command("next") ?? .commandFailed }
    center.previousTrackCommand.addTarget { [weak self] _ in
      self?.command("prev") ?? .commandFailed
    }
    center.changePlaybackPositionCommand.addTarget { [weak self] event in
      guard let event = event as? MPChangePlaybackPositionCommandEvent else {
        return .commandFailed
      }
      return self?.command("seek", at: Int(event.positionTime * 1000)) ?? .commandFailed
    }
  }

  private func detach() {
    guard attached else { return }
    attached = false
    playing = false
    floatWasPlaying = false
    NotificationCenter.default.removeObserver(
      self, name: AVAudioSession.interruptionNotification, object: nil)
    let center = MPRemoteCommandCenter.shared()
    for command in [
      center.playCommand, center.pauseCommand, center.togglePlayPauseCommand,
      center.skipForwardCommand, center.skipBackwardCommand, center.nextTrackCommand,
      center.previousTrackCommand, center.changePlaybackPositionCommand,
    ] {
      command.removeTarget(nil)
    }
    info = [:]
    artwork = nil
    MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    release()
  }

  /// Gives the sound back, so the music this silenced plays on. A moment
  /// later, because a session cannot be let go with its player still open.
  private func release() {
    letGo?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self = self, !self.attached else { return }
      self.session.async {
        try? AVAudioSession.sharedInstance().setActive(
          false, options: .notifyOthersOnDeactivation)
      }
    }
    letGo = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
  }

  // MARK: Calls and other sound

  @objc private func interrupted(_ note: Notification) {
    guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
          let type = AVAudioSession.InterruptionType(rawValue: raw)
    else { return }
    let options = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
      .map(AVAudioSession.InterruptionOptions.init(rawValue:)) ?? []
    DispatchQueue.main.async { self.interruption(type, resume: options.contains(.shouldResume)) }
  }

  private func interruption(_ type: AVAudioSession.InterruptionType, resume: Bool) {
    guard attached else { return }
    if type == .began {
      floatWasPlaying = NativePip.shared.isPlaying
      // The player has been stopped by the phone already, and may have said so
      // before this arrived.
      let was = playing || Date().timeIntervalSince(stoppedAt) < 0.5
      say("interruption", ["event": "loss_transient", "wasPlaying": was])
      return
    }
    guard resume else { return }
    if NativePip.shared.isUp {
      if floatWasPlaying { NativePip.shared.play() }
    } else {
      say("interruption", ["event": "gain"])
    }
  }

  // MARK: Commands

  private func command(_ action: String, at positionMs: Int? = nil)
    -> MPRemoteCommandHandlerStatus
  {
    if NativePip.shared.isUp {
      return NativePip.shared.command(action, at: positionMs, step: step) ? .success : .noSuchContent
    }
    var args: [String: Any] = ["action": action]
    if let positionMs = positionMs { args["positionMs"] = positionMs }
    say("mediaCommand", args)
    return .success
  }

  private func say(_ method: String, _ args: [String: Any]) {
    DispatchQueue.main.async { self.channel?.invokeMethod(method, arguments: args) }
  }

  // MARK: What is playing

  private var step: Double {
    MPRemoteCommandCenter.shared().skipForwardCommand.preferredIntervals.first?.doubleValue ?? 10
  }

  private func setMetadata(_ args: [String: Any]) {
    guard attached else { return }
    info[MPMediaItemPropertyTitle] = args["title"] as? String
    info[MPMediaItemPropertyArtist] = args["subtitle"] as? String
    info[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.video.rawValue
    let duration = (args["durationMs"] as? NSNumber)?.doubleValue ?? 0
    info[MPMediaItemPropertyPlaybackDuration] = duration > 0 ? duration / 1000 : nil
    info[MPNowPlayingInfoPropertyIsLiveStream] = duration <= 0
    let url = args["artworkUrl"] as? String ?? ""
    if artwork?.url != url {
      artwork = (url, nil)
      info[MPMediaItemPropertyArtwork] = nil
      load(url)
    }
    show()
  }

  private func setState(_ args: [String: Any]) {
    guard attached else { return }
    let now = args["playing"] as? Bool ?? false
    if playing, !now { stoppedAt = Date() }
    playing = now
    let center = MPRemoteCommandCenter.shared()
    let seekable = args["seekable"] as? Bool ?? false
    if let seconds = args["seekSeconds"] as? NSNumber {
      center.skipForwardCommand.preferredIntervals = [seconds]
      center.skipBackwardCommand.preferredIntervals = [seconds]
    }
    center.skipForwardCommand.isEnabled = seekable
    center.skipBackwardCommand.isEnabled = seekable
    center.changePlaybackPositionCommand.isEnabled = seekable
    let floating = NativePip.shared.isUp
    center.nextTrackCommand.isEnabled = !floating && args["hasNext"] as? Bool ?? false
    center.previousTrackCommand.isEnabled = !floating && args["hasPrev"] as? Bool ?? false
    if floating { return }
    showPlayback(
      positionMs: (args["positionMs"] as? NSNumber)?.doubleValue ?? 0,
      rate: now ? (args["speed"] as? NSNumber)?.doubleValue ?? 1 : 0)
  }

  /// From `NativePip`, for as long as it is the one playing.
  func floating(positionMs: Int, rate: Float) {
    guard attached else { return }
    MPRemoteCommandCenter.shared().nextTrackCommand.isEnabled = false
    MPRemoteCommandCenter.shared().previousTrackCommand.isEnabled = false
    showPlayback(positionMs: Double(positionMs), rate: Double(rate))
  }

  private func showPlayback(positionMs: Double, rate: Double) {
    info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = positionMs / 1000
    info[MPNowPlayingInfoPropertyPlaybackRate] = rate
    show()
  }

  private func show() {
    // Nothing to name yet: a tile that says only "Sozo" helps nobody.
    guard info[MPMediaItemPropertyTitle] != nil else { return }
    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
  }

  private func load(_ address: String) {
    guard !address.isEmpty else { return }
    let link = address.hasPrefix("/") ? URL(fileURLWithPath: address) : URL(string: address)
    guard let link = link else { return }
    URLSession.shared.dataTask(with: link) { [weak self] data, _, _ in
      guard let data = data, let picture = Self.thumbnail(data) else { return }
      let art = MPMediaItemArtwork(boundsSize: picture.size) { _ in picture }
      DispatchQueue.main.async {
        guard let self = self, self.attached, self.artwork?.url == address else { return }
        self.artwork?.image = art
        self.info[MPMediaItemPropertyArtwork] = art
        self.show()
      }
    }.resume()
  }

  private static func thumbnail(_ data: Data) -> UIImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 720,
          ] as CFDictionary)
    else { return nil }
    return UIImage(cgImage: small)
  }
}
