import AVFoundation
import CVorbis
import RipeCore

/// Plays the soundscape: one looping voice per sound in the mix, alive only
/// while it is heard or fading away, so a silent Ripe holds no audio device
/// open. Blanket's sounds are Ogg Vorbis, which macOS cannot decode, so each
/// voice streams its file through stb_vorbis half a second at a time.
@MainActor
final class SoundEngine: NSObject {
  let available: Bool
  /// Told when a sound cannot be played.
  var failed: ((String) -> Void)?

  private let directory: URL
  private let engine = AVAudioEngine()
  private var voices: [String: Voice] = [:]
  private var wanted: [String: Float] = [:]
  private var fader: Timer?

  init(directory: URL) {
    self.directory = directory
    available = Model.sounds.allSatisfy {
      FileManager.default.isReadableFile(atPath: directory.appendingPathComponent($0 + ".ogg").path)
    }
    super.init()
    NotificationCenter.default.addObserver(
      self, selector: #selector(configurationChanged(_:)),
      name: .AVAudioEngineConfigurationChange, object: engine)
  }

  /// What should be heard: each sound's volume (the master volume times its
  /// own level). Sounds left out fade away.
  func update(_ next: [String: Float]) {
    wanted = next
    for (id, volume) in next {
      let voice: Voice
      if let existing = voices[id] {
        voice = existing
      } else {
        guard let made = Voice(id: id, url: directory.appendingPathComponent(id + ".ogg")), start(made) else {
          failed?(id)
          continue
        }
        voices[id] = made
        voice = made
      }
      voice.volume = volume
      if voice.fadeTo != 1 { voice.fade(to: 1, over: 0.6) }
      voice.node.volume = voice.gain * volume
    }
    for (id, voice) in voices where next[id] == nil && voice.fadeTo != 0 {
      voice.fade(to: 0, over: 0.9)
    }
    if fader == nil && !voices.isEmpty {
      let timer = Timer(timeInterval: 1.0 / 30.0, target: self, selector: #selector(step), userInfo: nil, repeats: true)
      RunLoop.main.add(timer, forMode: .common)
      fader = timer
    }
  }

  /// Silence at once, without fading: the app is quitting.
  func stopAll() {
    for voice in voices.values { voice.stop(in: engine) }
    voices = [:]
    fader?.invalidate()
    fader = nil
    engine.stop()
  }

  private func start(_ voice: Voice) -> Bool {
    engine.attach(voice.node)
    engine.connect(voice.node, to: engine.mainMixerNode, format: voice.format)
    voice.node.volume = 0
    if !engine.isRunning {
      do {
        try engine.start()
      } catch {
        engine.detach(voice.node)
        NSLog("Ripe: could not start audio: \(error.localizedDescription)")
        return false
      }
    }
    voice.begin()
    return true
  }

  /// Moves every fade along. Fades ease out, so a sound joining the mix does
  /// not land at full volume and the end of a session is not a cut.
  @objc private func step() {
    let now = Date()
    var moving = false
    for (id, voice) in voices {
      let t = voice.fadeLength > 0 ? now.timeIntervalSince(voice.fadeStart) / voice.fadeLength : 1
      voice.gain = voice.fadeFrom + (voice.fadeTo - voice.fadeFrom) * Float(Ease.outCubic(t))
      voice.node.volume = voice.gain * voice.volume
      if t < 1 {
        moving = true
      } else if voice.fadeTo == 0 {
        voice.stop(in: engine)
        voices[id] = nil
      }
    }
    if !moving {
      fader?.invalidate()
      fader = nil
    }
    if voices.isEmpty && engine.isRunning { engine.stop() }
  }

  /// The output device changed (headphones, AirPods): the engine has
  /// stopped, so the mix is built again on the new device.
  @objc nonisolated private func configurationChanged(_ note: Notification) {
    Task { @MainActor in self.rebuild() }
  }

  private func rebuild() {
    let mix = wanted
    for voice in voices.values { voice.stop(in: engine) }
    voices = [:]
    engine.stop()
    update(mix)
  }
}

/// One sound, streamed from its file and looped without a gap. Decoding
/// happens on the voice's own queue; the main thread only starts, fades and
/// stops it.
final class Voice {
  let id: String
  let node = AVAudioPlayerNode()
  let format: AVAudioFormat

  // The fade, driven by SoundEngine on the main thread.
  var volume: Float = 0
  var gain: Float = 0
  var fadeFrom: Float = 0
  var fadeTo: Float = 0
  var fadeStart = Date.distantPast
  var fadeLength: TimeInterval = 0

  private let queue: DispatchQueue
  private let chunk: AVAudioFrameCount
  // Touched only on `queue`.
  private var reader: OpaquePointer?
  private var stopped = false

  init?(id: String, url: URL) {
    var channels: Int32 = 0
    var rate: Int32 = 0
    let opened: OpaquePointer? = url.withUnsafeFileSystemRepresentation { path in
      guard let path = path else { return nil }
      return ripe_vorbis_open(path, &channels, &rate)
    }
    guard let reader = opened else { return nil }
    guard rate > 0, let format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: AVAudioChannelCount(channels)) else {
      ripe_vorbis_close(reader)
      return nil
    }
    self.id = id
    self.reader = reader
    self.format = format
    self.chunk = AVAudioFrameCount(rate / 2)
    self.queue = DispatchQueue(label: "ripe.voice." + id, qos: .userInitiated)
  }

  /// The voice owns its reader: whichever way the voice goes, including one
  /// that never got to play, the file is closed exactly once.
  deinit {
    if let reader = reader { ripe_vorbis_close(reader) }
  }

  func fade(to target: Float, over seconds: TimeInterval) {
    fadeFrom = gain
    fadeTo = target
    fadeStart = Date()
    fadeLength = seconds
  }

  /// Queues the first second and a half and starts playing.
  func begin() {
    queue.sync {
      for _ in 0..<3 { scheduleNext() }
    }
    node.play()
  }

  func stop(in engine: AVAudioEngine) {
    queue.sync { stopped = true }
    node.stop()
    engine.detach(node)
    queue.async { [self] in
      if let reader = reader { ripe_vorbis_close(reader) }
      reader = nil
    }
  }

  /// Decodes the next half second and queues it; when the player is done
  /// with it, the next one follows. Runs on `queue`.
  private func scheduleNext() {
    guard !stopped, let reader = reader,
          let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk),
          let data = buffer.floatChannelData
    else { return }
    let right: UnsafeMutablePointer<Float>? = format.channelCount > 1 ? data[1] : nil
    let got = ripe_vorbis_read_looping(reader, data[0], right, Int32(chunk))
    guard got > 0 else { return }
    buffer.frameLength = AVAudioFrameCount(got)
    node.scheduleBuffer(buffer, completionCallbackType: .dataConsumed) { [weak self] _ in
      guard let self = self else { return }
      self.queue.async { self.scheduleNext() }
    }
  }
}
