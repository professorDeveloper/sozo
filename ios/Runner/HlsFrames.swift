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
/// stream kept for a minute after a drag.
final class HlsFrames {
  static let shared = HlsFrames()

  private static let maxWidth: CGFloat = 480
  private static let linger: TimeInterval = 60
  /// Below the Dart side's 20 s, so it is this that answers.
  private static let wait: TimeInterval = 18

  private var player: AVPlayer?
  private var output: AVPlayerItemVideoOutput?
  private var url: String?
  private var generation: Int64 = 0
  private var asked = 0
  private var last: (at: CMTime, bytes: Data)?
  private var release: DispatchWorkItem?
  private let encoder = DispatchQueue(label: "soplay.hls-frames", qos: .userInitiated)
  private let context = CIContext(options: [.cacheIntermediates: false])

  func open(_ address: String, headers: [String: String], generation: Int64) -> Bool {
    guard generation >= self.generation, let link = URL(string: address) else { return false }
    self.generation = generation
    release?.cancel()
    if url == address, player?.currentItem?.status != .failed, player != nil { return true }
    drop()
    let item = AVPlayerItem(asset: AVURLAsset(
      url: link,
      options: headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": headers]
    ))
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
    guard generation == self.generation, let player = player, let output = output,
          let item = player.currentItem
    else {
      done(nil)
      return
    }
    asked += 1
    let ask = asked
    let deadline = Date().addingTimeInterval(Self.wait)
    var landed: Date?
    player.seek(
      to: CMTime(value: CMTimeValue(max(positionMs, 0)), timescale: 1000),
      toleranceBefore: CMTime(value: 4, timescale: 1),
      toleranceAfter: CMTime(value: 1, timescale: 1)
    ) { finished in
      if finished { DispatchQueue.main.async { landed = Date() } }
    }

    func look() {
      guard ask == asked, item.status != .failed, Date() < deadline else {
        done(nil)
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
            done(bytes)
          }
          return
        }
        // Two positions on one keyframe: there is nothing new to copy.
        if Date().timeIntervalSince(since) > 0.5, let last = last,
           abs(CMTimeGetSeconds(last.at) - CMTimeGetSeconds(now)) < 1 {
          done(last.bytes)
          return
        }
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.02, execute: look)
    }
    look()
  }

  /// A finger lifted: the stream stays for the next drag, for a while.
  func close(generation: Int64) {
    guard generation >= self.generation else { return }
    self.generation = generation
    asked += 1
    release?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.drop() }
    release = work
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.linger, execute: work)
  }

  private func drop() {
    asked += 1
    player?.replaceCurrentItem(with: nil)
    player = nil
    output = nil
    url = nil
    last = nil
  }

  private func encode(_ picture: CVPixelBuffer, done: @escaping (Data?) -> Void) {
    encoder.async { [context] in
      var image = CIImage(cvPixelBuffer: picture)
      let scale = Self.maxWidth / image.extent.width
      if scale < 1 {
        image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
      }
      let bytes = context.createCGImage(image, from: image.extent.integral)
        .flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.72) }
      DispatchQueue.main.async { done(bytes) }
    }
  }
}
