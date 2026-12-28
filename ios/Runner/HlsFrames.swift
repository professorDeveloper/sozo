import AVFoundation
import CoreImage
import UIKit

/// Seek-bar frames for HLS, which `AVAssetImageGenerator` refuses (-11800)
/// unless the stream carries an I-frame playlist, and hardly any does.
///
/// A second, silent player on the lightest variant is sought to the position
/// and its picture copied; it never plays, so it takes no part in the audio
/// session. The contract is Android's `HlsFramePreview`: one request at a
/// time, `generation` telling an old session's calls from a new one's, and the
/// stream kept for a while after a drag.
///
/// Everything here runs on `work`, never on the platform thread. The poll loop
/// below acquires a real pixel buffer, and when it was re-armed on the main
/// queue it woke the main thread fifty times a second for the whole wait — the
/// scrub stutter where the preview card and the bar moved in steps instead of
/// following the finger. The entry points hop onto `work` themselves rather
/// than trusting every caller to do it, which is also what keeps `asked` and
/// `generation` single-threaded.
final class HlsFrames {
  static let shared = HlsFrames()

  private static let maxWidth: CGFloat = 480
  /// The stream is cheap to reopen and expensive to keep: a whole extra HLS
  /// pull sitting next to playback. Long enough to cover a finger lifting
  /// between two drags, not a minute of it.
  private static let linger: TimeInterval = 10
  /// Well below the Dart side's 20 s, so it is this that answers; if no frame
  /// has arrived in six seconds the stream is not going to produce one and
  /// polling longer only costs battery.
  private static let wait: TimeInterval = 6

  private var player: AVPlayer?
  private var output: AVPlayerItemVideoOutput?
  private var url: String?
  private var generation: Int64 = 0
  private var asked = 0
  private var last: (at: CMTime, bytes: Data)?
  private var release: DispatchWorkItem?
  private let work = DispatchQueue(label: "soplay.hls-frames.work", qos: .userInitiated)
  private let encoder = DispatchQueue(label: "soplay.hls-frames", qos: .userInitiated)
  private let context = CIContext(options: [.cacheIntermediates: false])

  func open(
    _ address: String,
    headers: [String: String],
    generation: Int64,
    done: @escaping (Bool) -> Void
  ) {
    work.async { [weak self] in
      let ok = self?.openNow(address, headers: headers, generation: generation) ?? false
      DispatchQueue.main.async { done(ok) }
    }
  }

  private func openNow(_ address: String, headers: [String: String], generation: Int64) -> Bool {
    guard generation >= self.generation, let link = URL(string: address) else { return false }
    self.generation = generation
    release?.cancel()
    if url == address, player?.currentItem?.status != .failed, player != nil { return true }
    drop()
    let item = AVPlayerItem(asset: AVURLAsset(
      url: link,
      options: headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": headers]
    ))
    // Without these two the ABR logic picks the top rendition, so the preview
    // became a second full-bitrate stream fighting playback for bandwidth —
    // and `automaticallyWaitsToMinimizeStalling = false` below makes it pull
    // at once. The JPEG is capped at 480 px wide anyway, so a 640x360 variant
    // loses nothing. A single-variant playlist ignores both, which is fine:
    // there is no lighter rendition to ask for.
    item.preferredPeakBitRate = 400_000
    item.preferredMaximumResolution = CGSize(width: 640, height: 360)
    let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
    ])
    item.add(output)
    item.preferredForwardBufferDuration = 1
    let player = AVPlayer(playerItem: item)
    player.isMuted = true
    player.automaticallyWaitsToMinimizeStalling = false
    player.allowsExternalPlayback = false
    self.player = player
    self.output = output
    url = address
    return true
  }

  func frame(_ positionMs: Int64, generation: Int64, done: @escaping (Data?) -> Void) {
    work.async { [weak self] in
      guard let self = self else {
        DispatchQueue.main.async { done(nil) }
        return
      }
      self.frameNow(positionMs, generation: generation, done: done)
    }
  }

  private func frameNow(_ positionMs: Int64, generation: Int64, done: @escaping (Data?) -> Void) {
    // The channel reply has to be made on the platform thread, so every exit
    // from the loop goes through this and nothing else calls `done` directly.
    func finish(_ bytes: Data?) {
      DispatchQueue.main.async { done(bytes) }
    }
    guard generation == self.generation, let player = player, let output = output,
          let item = player.currentItem
    else {
      finish(nil)
      return
    }
    asked += 1
    let ask = asked
    let started = Date()
    let deadline = started.addingTimeInterval(Self.wait)
    var landed: Date?
    player.seek(
      to: CMTime(value: CMTimeValue(max(positionMs, 0)), timescale: 1000),
      toleranceBefore: CMTime(value: 4, timescale: 1),
      toleranceAfter: CMTime(value: 1, timescale: 1)
    ) { [weak self] finished in
      if finished { self?.work.async { landed = Date() } }
    }

    func look() {
      guard ask == asked, item.status != .failed, Date() < deadline else {
        finish(nil)
        return
      }
      if let since = landed {
        let now = item.currentTime()
        var shown = CMTime.invalid
        if output.hasNewPixelBuffer(forItemTime: now),
           let picture = output.copyPixelBuffer(forItemTime: now, itemTimeForDisplay: &shown) {
          encode(picture) { [weak self] bytes in
            if let self = self, ask == self.asked, let bytes = bytes {
              self.last = (shown, bytes)
            }
            finish(bytes)
          }
          return
        }
        // Two positions on one keyframe: there is nothing new to copy.
        if Date().timeIntervalSince(since) > 0.5, let last = last,
           abs(CMTimeGetSeconds(last.at) - CMTimeGetSeconds(now)) < 1 {
          finish(last.bytes)
          return
        }
      }
      // A frame usually shows up in the first fraction of a second, so poll
      // tightly at first and then back off: a flat 20 ms for the whole wait
      // spends almost all of its wake-ups on the streams that never answer.
      let elapsed = Date().timeIntervalSince(started)
      let step: TimeInterval = elapsed < 0.3 ? 0.02 : (elapsed < 1 ? 0.06 : 0.12)
      work.asyncAfter(deadline: .now() + step, execute: look)
    }
    look()
  }

  /// A finger lifted: the stream stays for the next drag, for a while.
  func close(generation: Int64) {
    work.async { [weak self] in
      guard let self = self, generation >= self.generation else { return }
      self.generation = generation
      self.asked += 1
      self.release?.cancel()
      let later = DispatchWorkItem { [weak self] in self?.drop() }
      self.release = later
      self.work.asyncAfter(deadline: .now() + Self.linger, execute: later)
    }
  }

  private func drop() {
    asked += 1
    player?.replaceCurrentItem(with: nil)
    player = nil
    output = nil
    url = nil
    last = nil
  }

  /// Calls back on `work`, so the caller can touch `last` and `asked` without
  /// leaving the one queue that owns them.
  private func encode(_ picture: CVPixelBuffer, done: @escaping (Data?) -> Void) {
    encoder.async { [context, work] in
      var image = CIImage(cvPixelBuffer: picture)
      let scale = Self.maxWidth / image.extent.width
      if scale < 1 {
        image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
      }
      let bytes = context.createCGImage(image, from: image.extent.integral)
        .flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.72) }
      work.async { done(bytes) }
    }
  }
}
