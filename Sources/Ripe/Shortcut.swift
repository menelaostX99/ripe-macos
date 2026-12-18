import AppKit
import Carbon.HIToolbox
import SwiftUI

/// A key with modifiers: the global shortcut, as saved and shown.
struct KeyCombo: Equatable {
  var keyCode: UInt16
  var modifiers: NSEvent.ModifierFlags
  /// What the key is called, as it was typed: "P", "Space", "F5".
  var key: String

  /// Control-Option-P: unlikely to be taken, easy to reach.
  static let standard = KeyCombo(keyCode: UInt16(kVK_ANSI_P), modifiers: [.control, .option], key: "P")

  static let allowed: NSEvent.ModifierFlags = [.command, .option, .control, .shift]

  /// "⌃⌥P", in the order macOS writes modifiers.
  var label: String {
    var text = ""
    if modifiers.contains(.control) { text += "⌃" }
    if modifiers.contains(.option) { text += "⌥" }
    if modifiers.contains(.shift) { text += "⇧" }
    if modifiers.contains(.command) { text += "⌘" }
    return text + key
  }

  var carbonModifiers: UInt32 {
    var flags: UInt32 = 0
    if modifiers.contains(.command) { flags |= UInt32(cmdKey) }
    if modifiers.contains(.option) { flags |= UInt32(optionKey) }
    if modifiers.contains(.control) { flags |= UInt32(controlKey) }
    if modifiers.contains(.shift) { flags |= UInt32(shiftKey) }
    return flags
  }

  /// The name of a key that does not type a character.
  static func name(of keyCode: UInt16) -> String? {
    let names: [Int: String] = [
      kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_ForwardDelete: "⌦",
      kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
      kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
      kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
      kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
      kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18",
    ]
    return names[Int(keyCode)]
  }
}

/// One system-wide hot key, through Carbon: it works from any app and needs
/// no Accessibility permission.
final class HotKey {
  var action: (() -> Void)?
  private var hotKey: EventHotKeyRef?
  private var handler: EventHandlerRef?

  /// Returns false when the combination is taken by another app.
  func register(_ combo: KeyCombo) -> Bool {
    unregister()
    if handler == nil {
      var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
      InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
        guard let userData = userData else { return OSStatus(eventNotHandledErr) }
        Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue().action?()
        return 0
      }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
    let id = EventHotKeyID(signature: OSType(0x5249_5045), id: 1) // "RIPE"
    let status = RegisterEventHotKey(UInt32(combo.keyCode), combo.carbonModifiers, id,
                                     GetApplicationEventTarget(), 0, &hotKey)
    return status == 0
  }

  func unregister() {
    if let current = hotKey {
      UnregisterEventHotKey(current)
      hotKey = nil
    }
  }
}

/// The global shortcut that starts or pauses the timer: saved on this Mac,
/// shown in the options, and changed by typing a new one there.
@MainActor
final class GlobalShortcut: ObservableObject {
  /// nil when the user removed it.
  @Published private(set) var combo: KeyCombo?
  /// The options row is waiting for a new combination.
  @Published private(set) var recording = false
  /// Another app already holds the combination.
  @Published private(set) var taken = false

  private let hotKey = HotKey()
  private let defaults = UserDefaults.standard

  init() {
    combo = GlobalShortcut.load(from: defaults)
    register()
  }

  var onPress: (() -> Void)? {
    get { hotKey.action }
    set { hotKey.action = newValue }
  }

  func startRecording() {
    hotKey.unregister()
    taken = false
    recording = true
  }

  func stopRecording() {
    guard recording else { return }
    recording = false
    register()
  }

  /// A key pressed while recording. Esc cancels, Delete removes the
  /// shortcut, and a key with ⌘, ⌥ or ⌃ becomes the new one.
  func record(_ event: NSEvent) -> Bool {
    guard recording else { return false }
    let modifiers = event.modifierFlags.intersection(KeyCombo.allowed)
    let plain = modifiers.isEmpty
    if plain && Int(event.keyCode) == kVK_Escape {
      stopRecording()
    } else if plain && (Int(event.keyCode) == kVK_Delete || Int(event.keyCode) == kVK_ForwardDelete) {
      save(nil)
    } else if modifiers.intersection([.command, .option, .control]).isEmpty {
      // A shortcut without ⌘, ⌥ or ⌃ would fire while typing.
      NSSound.beep()
    } else {
      let typed = (event.charactersIgnoringModifiers ?? "").uppercased()
      let key = KeyCombo.name(of: event.keyCode) ?? (typed.isEmpty ? "?" : typed)
      save(KeyCombo(keyCode: event.keyCode, modifiers: modifiers, key: key))
    }
    return true
  }

  private func save(_ next: KeyCombo?) {
    combo = next
    if let next = next {
      defaults.set(false, forKey: "shortcut.off")
      defaults.set(Int(next.keyCode), forKey: "shortcut.keyCode")
      defaults.set(Int(next.modifiers.rawValue), forKey: "shortcut.modifiers")
      defaults.set(next.key, forKey: "shortcut.key")
    } else {
      defaults.set(true, forKey: "shortcut.off")
    }
    recording = false
    register()
  }

  private func register() {
    hotKey.unregister()
    guard let combo = combo else {
      taken = false
      return
    }
    taken = !hotKey.register(combo)
  }

  private static func load(from defaults: UserDefaults) -> KeyCombo? {
    if defaults.bool(forKey: "shortcut.off") { return nil }
    // Saved values are checked before use: anything out of range, or a
    // shortcut with no ⌘, ⌥ or ⌃, falls back to the standard one.
    guard let key = defaults.string(forKey: "shortcut.key"), !key.isEmpty, key.count <= 8,
          let keyCode = UInt16(exactly: defaults.integer(forKey: "shortcut.keyCode")),
          let raw = UInt(exactly: defaults.integer(forKey: "shortcut.modifiers"))
    else { return .standard }
    let modifiers = NSEvent.ModifierFlags(rawValue: raw).intersection(KeyCombo.allowed)
    if modifiers.intersection([.command, .option, .control]).isEmpty { return .standard }
    return KeyCombo(keyCode: keyCode, modifiers: modifiers, key: key)
  }
}

/// The settings row: the shortcut as a keycap. Click it, then type a new one.
@MainActor
struct ShortcutRow: View {
  @ObservedObject var shortcut: GlobalShortcut

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(L.t("option.shortcut"))
        Spacer(minLength: 12)
        Button {
          if shortcut.recording { shortcut.stopRecording() } else { shortcut.startRecording() }
        } label: {
          Text(shortcut.recording ? L.t("shortcut.press") : (shortcut.combo?.label ?? L.t("shortcut.none")))
            .font(Theme.font(12, .medium))
            .foregroundColor(shortcut.recording ? Theme.accent : Theme.fg)
            .padding(.horizontal, 10)
            .frame(minWidth: 64)
            .frame(height: 22)
            .background(
              RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill((shortcut.recording ? Theme.accent : Theme.fg).opacity(shortcut.recording ? 0.12 : 0.08))
            )
            .overlay(
              RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(shortcut.recording ? Theme.accent : Theme.fg.opacity(0.12), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
      }
      if shortcut.recording || shortcut.taken {
        Text(L.t(shortcut.recording ? "shortcut.hint" : "shortcut.taken"))
          .font(Theme.font(11))
          .foregroundColor(shortcut.taken && !shortcut.recording ? Theme.accent : Theme.dim)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}
