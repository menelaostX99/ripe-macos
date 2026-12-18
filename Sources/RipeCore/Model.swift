import Foundation
import CoreFoundation

// The timer's rules and the settings' shape, ported from Model.js so the Mac
// app and the Omarchy plugin agree on every rule and read the same files.
// Pure functions of their inputs: no AppKit, no I/O (see Tests/).

public enum Phase: String, CaseIterable {
  case focus
  case rest = "break"

  public var other: Phase { self == .focus ? .rest : .focus }
}

public enum Status: String {
  case idle, running, paused
}

/// The on/off options, in the order the panel lists them.
public enum Flag: String, CaseIterable {
  case autoBreaks, autoFocus, soundsWithFocus, focusDnd, keepAwake, chime, overlay
}

public struct Mix: Equatable {
  public var name: String
  public var active: [String]
  public var levels: [String: Double]

  public init(name: String, active: [String], levels: [String: Double]) {
    self.name = name
    self.active = active
    self.levels = levels
  }
}

public struct RipeSettings: Equatable {
  public var focus = 25
  public var rest = 5
  public var autoBreaks = true
  public var autoFocus = false
  public var chime = true
  public var overlay = true
  public var soundsWithFocus = true
  public var focusDnd = false
  public var keepAwake = false
  public var master = 0.6
  public var active: [String] = []
  public var levels: [String: Double] = [:]
  public var mixes: [Mix] = []

  public init() {}

  public func minutes(_ phase: Phase) -> Int {
    phase == .focus ? focus : rest
  }

  public mutating func setMinutes(_ minutes: Int, for phase: Phase) {
    if phase == .focus { focus = minutes } else { rest = minutes }
  }

  public func level(_ sound: String) -> Double {
    levels[sound] ?? Model.defaultLevel
  }

  public subscript(flag: Flag) -> Bool {
    get {
      switch flag {
      case .autoBreaks: return autoBreaks
      case .autoFocus: return autoFocus
      case .soundsWithFocus: return soundsWithFocus
      case .focusDnd: return focusDnd
      case .keepAwake: return keepAwake
      case .chime: return chime
      case .overlay: return overlay
      }
    }
    set {
      switch flag {
      case .autoBreaks: autoBreaks = newValue
      case .autoFocus: autoFocus = newValue
      case .soundsWithFocus: soundsWithFocus = newValue
      case .focusDnd: focusDnd = newValue
      case .keepAwake: keepAwake = newValue
      case .chime: chime = newValue
      case .overlay: overlay = newValue
      }
    }
  }

  /// The settings as written to settings.json, in the plugin's format.
  public var json: [String: Any] {
    var out: [String: Any] = [
      "focus": focus,
      "break": rest,
      "master": master,
      "active": active,
      "levels": levels,
      "mixes": mixes.map { mix -> [String: Any] in
        ["name": mix.name, "active": mix.active, "levels": mix.levels]
      },
    ]
    for flag in Flag.allCases { out[flag.rawValue] = self[flag] }
    return out
  }
}

/// The timer is a plain value, and every change to it is a function from
/// the old value (and the time, passed in) to a new one. Times are
/// milliseconds since 1970, as in the plugin's state.json.
public struct RipeTimer: Equatable {
  public var phase: Phase
  public var status: Status
  public var endsAt: Double
  public var remainingMs: Double
  public var plannedMs: Double

  public init(phase: Phase, status: Status, endsAt: Double, remainingMs: Double, plannedMs: Double) {
    self.phase = phase
    self.status = status
    self.endsAt = endsAt
    self.remainingMs = remainingMs
    self.plannedMs = plannedMs
  }

  public static func idle(_ phase: Phase) -> RipeTimer {
    RipeTimer(phase: phase, status: .idle, endsAt: 0, remainingMs: 0, plannedMs: 0)
  }
}

/// What the state file holds: the timer, and what Ripe switched on for the
/// session and still has to hand back.
public struct SavedState: Equatable {
  public var phase: Phase
  public var status: Status
  public var endsAt: Double
  public var remainingMs: Double
  public var plannedMs: Double
  public var heldDnd: Bool
  public var heldAwake: Bool
  /// A Do Not Disturb shortcut started but its outcome is unknown.
  public var dndUncertain: Bool
  public var dndSuppressed: Bool
}

public struct Finish: Equatable {
  public let timer: RipeTimer
  public let finished: Phase
  public let minutes: Int
  public let auto: Bool
}

public struct Missed: Equatable {
  public let phase: Phase
  public let minutes: Int
  public let endedAt: Double

  public init(phase: Phase, minutes: Int, endedAt: Double) {
    self.phase = phase
    self.minutes = minutes
    self.endedAt = endedAt
  }
}

public struct Restored: Equatable {
  public let timer: RipeTimer
  public let missed: Missed?
}

public enum Model {
  /// Blanket's sounds, in the order Blanket lists them.
  public static let sounds = [
    "rain", "storm", "wind", "waves", "stream", "birds", "summer-night",
    "fireplace", "coffee-shop", "city", "train", "boat", "white-noise", "pink-noise",
  ]

  public static let limits: [Phase: ClosedRange<Int>] = [.focus: 1...180, .rest: 1...60]
  public static let presets: [Phase: [Int]] = [.focus: [15, 25, 45, 60, 90], .rest: [5, 10, 15, 20, 30]]

  public static let maxMixes = 8
  public static let maxMixName = 24
  public static let defaultLevel = 0.6

  public static let maxSessionMs = maximumMs(for: .focus)

  public static func maximumMs(for phase: Phase) -> Double {
    Double(limits[phase]!.upperBound) * 60000
  }

  /// A running session is never adjusted to less than this.
  public static let minLeftMs: Double = 1000

  // ---- JavaScript's coercions, for values read from JSON

  /// `Number(value)`: nil stands for undefined.
  static func number(_ value: Any?) -> Double {
    guard let value = value else { return .nan }
    if value is NSNull { return 0 }
    if let text = value as? String {
      let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
      return trimmed.isEmpty ? 0 : (Double(trimmed) ?? .nan)
    }
    if let number = value as? NSNumber { return number.doubleValue }
    return .nan
  }

  /// A true JSON boolean, never a number standing in for one.
  static func boolean(_ value: Any?) -> Bool? {
    guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
    return number.boolValue
  }

  /// `Math.round`: halves go up.
  static func round(_ value: Double) -> Double {
    (value + 0.5).rounded(.down)
  }

  static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
    max(low, min(high, value))
  }

  public static func clampMinutes(_ value: Any?, _ phase: Phase) -> Int {
    var n = round(number(value))
    if !n.isFinite { n = Double(RipeSettings().minutes(phase)) }
    let range = limits[phase]!
    return Int(clamp(n, Double(range.lowerBound), Double(range.upperBound)))
  }

  // ---- settings

  /// Settings read from disk are untrusted: keep known keys, coerce types,
  /// and drop anything else.
  public static func sanitizeSettings(_ raw: Any?) -> RipeSettings {
    let src = raw as? [String: Any] ?? [:]
    let defaults = RipeSettings()
    var out = RipeSettings()
    for phase in Phase.allCases {
      out.setMinutes(clampMinutes(src[phase.rawValue] ?? defaults.minutes(phase), phase), for: phase)
    }
    // The break length was called "short" before long breaks were dropped.
    if src["break"] == nil, let short = src["short"] {
      out.rest = clampMinutes(short, .rest)
    }
    for flag in Flag.allCases {
      out[flag] = boolean(src[flag.rawValue]) ?? defaults[flag]
    }
    let master = number(src["master"])
    out.master = master.isFinite ? clamp(master, 0, 1) : defaults.master
    out.active = sanitizeActive(src["active"])
    out.levels = sanitizeLevels(src["levels"])
    out.mixes = []
    if let mixes = src["mixes"] as? [Any] {
      for item in mixes where out.mixes.count < maxMixes {
        if let mix = sanitizeMix(item), mixIndex(out.mixes, mix.name) == nil { out.mixes.append(mix) }
      }
    }
    return out
  }

  /// Takes a settings value made in code and runs it through the same checks
  /// as one read from disk.
  public static func sanitize(_ settings: RipeSettings) -> RipeSettings {
    sanitizeSettings(settings.json)
  }

  static func sanitizeActive(_ raw: Any?) -> [String] {
    var out: [String] = []
    guard let list = raw as? [Any] else { return out }
    for item in list {
      if let id = item as? String, sounds.contains(id), !out.contains(id) { out.append(id) }
    }
    return out
  }

  static func sanitizeLevels(_ raw: Any?) -> [String: Double] {
    var out: [String: Double] = [:]
    guard let src = raw as? [String: Any] else { return out }
    for id in sounds {
      let level = number(src[id])
      if level.isFinite { out[id] = clamp(level, 0.05, 1) }
    }
    return out
  }

  /// A name is shown as plain text and matched without regard to case;
  /// control characters and surrounding space are dropped.
  public static func mixName(_ raw: Any?) -> String {
    guard let text = raw as? String else { return "" }
    var cleaned = ""
    var lastWasSpace = false
    for scalar in text.unicodeScalars {
      let control = scalar.value < 0x20 || scalar.value == 0x7f
      if control || CharacterSet.whitespacesAndNewlines.contains(scalar) {
        if !lastWasSpace { cleaned.append(" ") }
        lastWasSpace = true
      } else {
        cleaned.unicodeScalars.append(scalar)
        lastWasSpace = false
      }
    }
    let trimmed = cleaned.trimmingCharacters(in: .whitespaces)
    return String(trimmed.prefix(maxMixName)).trimmingCharacters(in: .whitespaces)
  }

  /// A saved mix holds only the sounds that are in it, each with its level.
  static func sanitizeMix(_ raw: Any?) -> Mix? {
    guard let src = raw as? [String: Any] else { return nil }
    let name = mixName(src["name"])
    let active = sanitizeActive(src["active"])
    if name.isEmpty || active.isEmpty { return nil }
    let all = sanitizeLevels(src["levels"])
    var levels: [String: Double] = [:]
    for id in active { levels[id] = all[id] ?? defaultLevel }
    return Mix(name: name, active: active, levels: levels)
  }

  public static func mixIndex(_ mixes: [Mix], _ name: String) -> Int? {
    let wanted = mixName(name).lowercased()
    return mixes.firstIndex { $0.name.lowercased() == wanted }
  }

  /// The saved mix that matches what is picked right now.
  public static func currentMix(_ settings: RipeSettings) -> Int? {
    let active = settings.active.sorted().joined(separator: ",")
    for (index, mix) in settings.mixes.enumerated() {
      if mix.active.sorted().joined(separator: ",") != active { continue }
      var same = true
      for id in mix.active where abs(settings.level(id) - (mix.levels[id] ?? defaultLevel)) > 0.005 {
        same = false
      }
      if same { return index }
    }
    return nil
  }

  /// Settings with the current selection saved under `name`, replacing a mix
  /// of the same name. Unchanged when there is nothing to save or no room.
  public static func withMix(_ settings: RipeSettings, _ name: String) -> RipeSettings {
    let raw: [String: Any] = ["name": name, "active": settings.active, "levels": settings.levels]
    guard let mix = sanitizeMix(raw) else { return settings }
    var out = settings
    if let at = mixIndex(out.mixes, mix.name) {
      out.mixes[at] = mix
    } else if out.mixes.count < maxMixes {
      out.mixes.append(mix)
    } else {
      return settings
    }
    return out
  }

  public static func withoutMix(_ settings: RipeSettings, _ name: String) -> RipeSettings {
    guard let at = mixIndex(settings.mixes, name) else { return settings }
    var out = settings
    out.mixes.remove(at: at)
    return out
  }

  /// Settings with a saved mix made the current selection. Levels of sounds
  /// outside the mix are kept, so they come back where they were left.
  public static func withMixLoaded(_ settings: RipeSettings, _ name: String) -> RipeSettings {
    guard let at = mixIndex(settings.mixes, name) else { return settings }
    let mix = settings.mixes[at]
    var out = settings
    out.active = mix.active
    for (id, level) in mix.levels { out.levels[id] = level }
    return out
  }

  // ---- state

  public static func sanitizeState(_ raw: Any?) -> SavedState {
    let src = raw as? [String: Any] ?? [:]
    let phase = Phase(rawValue: src["phase"] as? String ?? "") ?? .focus
    let ceiling = maximumMs(for: phase)
    let endsAt = number(src["endsAt"])
    let remainingMs = number(src["remainingMs"])
    let plannedMs = number(src["plannedMs"])
    return SavedState(
      phase: phase,
      status: Status(rawValue: src["status"] as? String ?? "") ?? .idle,
      endsAt: endsAt.isFinite ? endsAt : 0,
      remainingMs: remainingMs.isFinite ? clamp(remainingMs, 0, ceiling) : 0,
      plannedMs: plannedMs.isFinite ? clamp(plannedMs, 0, ceiling) : 0,
      heldDnd: boolean(src["heldDnd"]) == true,
      heldAwake: boolean(src["heldAwake"]) == true,
      dndUncertain: boolean(src["dndUncertain"]) == true,
      dndSuppressed: boolean(src["dndSuppressed"]) == true
    )
  }

  // ---- the timer

  public static func phaseMs(_ settings: RipeSettings, _ phase: Phase) -> Double {
    Double(settings.minutes(phase)) * 60000
  }

  /// What is left on the clock at `now`.
  public static func remaining(_ timer: RipeTimer, _ settings: RipeSettings, _ now: Double) -> Double {
    switch timer.status {
    case .running: return max(0, timer.endsAt - now)
    case .paused: return timer.remainingMs
    case .idle: return phaseMs(settings, timer.phase)
    }
  }

  /// Start the current phase, or pick a paused one back up. `ms` forces a
  /// fresh run of that length, whatever the timer was doing.
  public static func begin(_ timer: RipeTimer, _ settings: RipeSettings, _ now: Double, ms: Double? = nil) -> RipeTimer {
    if timer.status == .running && ms == nil { return timer }
    let resume = timer.status == .paused && ms == nil
    let left = resume ? timer.remainingMs : (ms ?? phaseMs(settings, timer.phase))
    var next = timer
    next.status = .running
    next.endsAt = now + left
    next.remainingMs = 0
    next.plannedMs = resume ? timer.plannedMs : left
    return next
  }

  public static func pause(_ timer: RipeTimer, _ now: Double) -> RipeTimer {
    guard timer.status == .running else { return timer }
    var next = timer
    next.status = .paused
    next.remainingMs = max(0, timer.endsAt - now)
    next.endsAt = 0
    return next
  }

  public static func select(_ timer: RipeTimer, _ phase: Phase) -> RipeTimer {
    if phase == timer.phase && timer.status == .idle { return timer }
    return .idle(phase)
  }

  /// Move the end of the session on the clock by `deltaMs`, for this session
  /// only: the saved length of the phase is not touched. An idle timer has
  /// no session to move.
  public static func adjust(_ timer: RipeTimer, _ deltaMs: Double, _ now: Double) -> RipeTimer {
    if timer.status == .idle || !deltaMs.isFinite || deltaMs == 0 { return timer }
    let left = timer.status == .running ? timer.endsAt - now : timer.remainingMs
    let ceiling = maximumMs(for: timer.phase)
    let next = clamp(left + deltaMs, minLeftMs, ceiling)
    let planned = clamp(timer.plannedMs + (next - left), minLeftMs, ceiling)
    var out = timer
    if timer.status == .running {
      out.endsAt = now + next
    } else {
      out.remainingMs = next
    }
    out.plannedMs = planned
    return out
  }

  static func wholeMinutes(_ ms: Double) -> Int {
    max(1, Int(round(ms / 60000)))
  }

  /// The running phase has reached its end. Returns the timer lined up on
  /// the other phase (already running when that phase starts by itself),
  /// with what just finished.
  public static func finish(_ timer: RipeTimer, _ settings: RipeSettings, _ now: Double) -> Finish {
    let finished = timer.phase
    var next = RipeTimer.idle(finished.other)
    let auto = next.phase == .focus ? settings.autoFocus : settings.autoBreaks
    if auto { next = begin(next, settings, now) }
    return Finish(timer: next, finished: finished, minutes: wholeMinutes(timer.plannedMs), auto: auto)
  }

  /// A timer read back from disk at `now`. A session whose end passed while
  /// nothing was watching is over: the other phase is lined up, nothing
  /// starts by itself, and `missed` says what ended and when.
  public static func restore(_ raw: Any?, _ now: Double) -> Restored {
    let state = sanitizeState(raw)
    let timer = RipeTimer(phase: state.phase, status: state.status, endsAt: state.endsAt,
                          remainingMs: state.remainingMs, plannedMs: state.plannedMs)
    // An end further off than any session can be is not a session: the
    // file is damaged, and the phase starts over at rest.
    if timer.status == .running && timer.endsAt - now > maximumMs(for: timer.phase) {
      return Restored(timer: .idle(timer.phase), missed: nil)
    }
    if timer.status != .running || now < timer.endsAt {
      return Restored(timer: timer, missed: nil)
    }
    return Restored(
      timer: .idle(timer.phase.other),
      missed: Missed(phase: timer.phase, minutes: wholeMinutes(timer.plannedMs), endedAt: timer.endsAt)
    )
  }

  // ---- the clock

  static func pad(_ n: Int) -> String {
    n < 10 ? "0\(n)" : String(n)
  }

  /// "24:59", or "1:04:59" past the hour. Rounds up so a fresh 25 minutes
  /// reads 25:00 and the last second reads 00:01, not 00:00.
  public static func clock(_ ms: Double) -> String {
    // Bounded before it becomes an integer, whatever it was handed.
    let seconds = ms.isFinite ? min(max(0, ms / 1000), 359_999) : 0
    let total = Int(seconds.rounded(.up))
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    return h > 0 ? "\(h):\(pad(m)):\(pad(s))" : "\(pad(m)):\(pad(s))"
  }

  /// The same clock with every digit replaced by 0: the width to reserve.
  public static func clockTemplate(_ text: String) -> String {
    String(text.map { $0.isASCII && $0.isNumber ? "0" : $0 })
  }
}
