import Foundation

/// What to do about Do Not Disturb while Ripe is quitting.
public enum FocusQuitAction: Equatable {
  /// A shortcut is still running: wait for its result.
  case waitForResult
  /// Ripe switched Do Not Disturb on and nothing has tried to switch it off:
  /// run the Off shortcut, once.
  case requestOff
  /// Nothing is owed: quit.
  case finish
  /// Something is owed or unknown and there is no time or right to do more:
  /// quit, keep the obligation on file and tell the user to check Focus.
  case finishWithWarning
}

/// The quit decision, as a pure function of what is known.
///
/// - `held`: Ripe's last confirmed action was switching Do Not Disturb on.
/// - `pending`: a shortcut is running right now.
/// - `uncertain`: a shortcut started but its outcome is unknown.
/// - `offAttempted`: an Off has already been tried during this quit.
/// - `expired`: the time allowed for quitting has run out.
///
/// A running shortcut by itself is never a reason to run Off: only a
/// confirmed On is.
public func focusQuitAction(held: Bool, pending: Bool, uncertain: Bool,
                            offAttempted: Bool, expired: Bool) -> FocusQuitAction {
  if uncertain { return .finishWithWarning }
  if pending { return expired ? .finishWithWarning : .waitForResult }
  if !held { return .finish }
  if expired || offAttempted { return .finishWithWarning }
  return .requestOff
}
