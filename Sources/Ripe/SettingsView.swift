import AppKit
import SwiftUI
import RipeCore

/// The Settings window: every option, grouped by when it matters.
@MainActor
struct SettingsView: View {
  @ObservedObject var store: RipeStore
  @ObservedObject var shortcut: GlobalShortcut
  // A plain AppStorage, not the property-wrapper macro form: Ripe builds
  // with the Command Line Tools.
  private let localAutomationState = AppStorage(wrappedValue: false, localAutomationKey)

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
        if store.dndUncertain {
          VStack(alignment: .leading, spacing: 8) {
            Text(L.t("dnd.unknown.body"))
              .font(Theme.font(11))
              .foregroundColor(Theme.accent)
              .fixedSize(horizontal: false, vertical: true)
            HStack {
              Button(L.t("dnd.unknown.off")) { store.resolveDndUncertainty(turnOff: true) }
              Button(L.t("dnd.unknown.fine")) { store.resolveDndUncertainty(turnOff: false) }
            }
          }
        }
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
        VStack(alignment: .leading, spacing: 4) {
          Toggle(L.t("option.localAutomation"), isOn: localAutomationState.projectedValue)
          Text(L.t("option.localAutomation.note"))
            .font(Theme.font(11))
            .foregroundColor(Theme.dim)
            .fixedSize(horizontal: false, vertical: true)
        }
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
