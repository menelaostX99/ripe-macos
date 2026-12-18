import Foundation

/// The session's Focus policy. Only the main actor in RipeStore drives it.
/// A saved claim from another process cannot tell us what Focus is active now.
public struct FocusControl {
  public enum Command: Equatable { case on, off, manualOff }
  public struct Request {
    public let id: UUID
    public let command: Command
  }

  public private(set) var held = false
  public private(set) var uncertain = false
  public private(set) var suppressed = false
  public private(set) var pending: Request?

  public init() {}

  public init(restoring saved: SavedState) {
    held = saved.heldDnd
    uncertain = saved.dndUncertain || held
    suppressed = saved.dndSuppressed
  }

  /// Every write, including a timer adjustment during a switch, keeps this marker.
  public var fields: [String: Bool] {
    ["heldDnd": held, "dndUncertain": uncertain || pending != nil,
     "dndSuppressed": suppressed]
  }

  public mutating func updateSession(_ timer: RipeTimer) {
    if timer.phase != .focus || timer.status == .idle { suppressed = false }
  }

  public mutating func reenable() {
    if pending == nil && !uncertain { suppressed = false }
  }

  public func automatic(wanted: Bool, ready: Bool) -> Command? {
    guard pending == nil, !uncertain, !suppressed, wanted != held else { return nil }
    if wanted { return ready ? .on : nil }
    return .off
  }

  /// The only way to obtain a launch request is to persist its marker first.
  public mutating func begin(_ command: Command, inSession: Bool,
                             persist: ([String: Bool]) -> Bool) -> Request? {
    guard pending == nil else { return nil }
    switch command {
    case .manualOff:
      guard uncertain else { return nil }
      suppressed = inSession
      uncertain = false
    case .on:
      guard !uncertain, !held, !suppressed, inSession else { return nil }
    case .off:
      guard !uncertain, held else { return nil }
    }
    let request = Request(id: UUID(), command: command)
    pending = request
    guard persist(fields) else {
      interrupt()
      return nil
    }
    return request
  }

  public mutating func leaveAlone(inSession: Bool) {
    guard uncertain, pending == nil else { return }
    held = false
    uncertain = false
    suppressed = inSession
  }

  /// Failure to launch still needs attention, especially for a requested Off.
  /// Never infer a successful On from the user's decision to request Off.
  public mutating func complete(_ id: UUID, outcome: ShortcutOutcome) -> Bool {
    guard let request = pending, request.id == id else { return false }
    pending = nil
    switch outcome {
    case .succeeded:
      held = request.command == .on
      uncertain = false
    case .unknown, .notRun:
      uncertain = true
    }
    return true
  }

  public mutating func interrupt() {
    pending = nil
    uncertain = true
  }
}
