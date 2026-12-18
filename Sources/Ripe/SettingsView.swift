import AppKit
import SwiftUI
import RipeCore

/// The Settings window: every option, grouped by when it matters.
@MainActor
struct SettingsView: View {
  @ObservedObject var store: RipeStore
  @ObservedObject var shortcut: GlobalShortcut

  var body: some View {
    Form {
      Section(L.t("settings.timer")) {
        toggle(.autoBreaks)
        toggle(.autoFocus)
      }
      Section(L.t("settings.timesup")) {
        toggle(.overlay)
        toggle(.chime)
      }
      Section(L.t("settings.focus")) {
        toggle(.soundsWithFocus)
        toggle(.keepAwake)
        toggle(.focusDnd)
        if store.settings.focusDnd && store.focusShortcuts == false {
          Text(L.t("dnd.setup"))
            .font(Theme.font(11))
            .foregroundColor(Theme.dim)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      Section(L.t("settings.general")) {
        ShortcutRow(shortcut: shortcut)
        Toggle(L.t("option.links"),
               isOn: Binding(get: { store.linksControl }, set: { store.setLinksControl($0) }))
        Toggle(L.t("option.launchAtLogin"),
               isOn: Binding(get: { store.launchAtLogin }, set: { store.setLaunchAtLogin($0) }))
      }
    }
    .formStyle(.grouped)
    .tint(Theme.accent)
    .frame(width: 460, height: 560)
  }

  private func toggle(_ flag: Flag) -> some View {
    Toggle(L.t("option." + flag.rawValue),
           isOn: Binding(get: { store.settings[flag] }, set: { store.setFlag(flag, $0) }))
  }
}
