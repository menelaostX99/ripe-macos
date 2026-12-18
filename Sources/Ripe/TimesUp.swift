import AppKit
import SwiftUI
import RipeCore

/// A borderless window that can still take the keyboard.
final class OverlayWindow: NSWindow {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
}

/// The time's-up screen: a see-through shade over every display, with the
/// message and what to do next in the middle. It takes the keyboard so it
/// cannot be typed through, and goes away on Esc, a click on the shade, or
/// any of its buttons.
///
/// It arrives while you are in the middle of something, so for its first
/// moments it answers to nothing: the keystroke or click that was already
/// on its way to your work must not be the one that dismisses it.
@MainActor
final class AlertController: NSObject {
  static let armDelay: TimeInterval = 0.7

  private let store: RipeStore
  private var windows: [NSWindow] = []
  private var leaving: [NSWindow] = []
  private var kind: Phase = .focus
  private var shownAt = Date.distantPast
  /// Which call for the screen is the one on show.
  private var shownID = -1
  /// The app that had the keyboard, to hand it back afterwards.
  private var previous: NSRunningApplication?

  var isShown: Bool { !windows.isEmpty }
  var armed: Bool { Date().timeIntervalSince(shownAt) >= Self.armDelay }

  init(store: RipeStore) {
    self.store = store
    super.init()
    NotificationCenter.default.addObserver(
      self, selector: #selector(screensChanged(_:)),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
  }

  /// Puts the screen up or takes it down to match the store.
  func sync() {
    if let alert = store.alert {
      if windows.isEmpty {
        show(alert)
      } else if shownID != store.alertID {
        replace(with: alert)
      }
    } else if !windows.isEmpty {
      hide()
    }
  }

  /// Another phase ran out while the screen was still up: every display is
  /// laid again for the new one, and the keys follow it. The app to hand
  /// the keyboard back to stays the one that had it first.
  private func replace(with alert: Phase) {
    for window in windows { window.orderOut(nil) }
    windows = []
    kind = alert
    shownAt = Date()
    shownID = store.alertID
    makeWindows(fadeIn: false)
    activateApp()
    let main = windows.first { $0.screen == NSScreen.main } ?? windows.first
    main?.makeKeyAndOrderFront(nil)
    for window in windows where window !== main { window.orderFrontRegardless() }
  }

  private func show(_ alert: Phase) {
    kind = alert
    shownAt = Date()
    shownID = store.alertID
    let front = NSWorkspace.shared.frontmostApplication
    previous = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front
    makeWindows(fadeIn: true)
    activateApp()
    let main = windows.first { $0.screen == NSScreen.main } ?? windows.first
    main?.makeKeyAndOrderFront(nil)
    for window in windows where window !== main { window.orderFrontRegardless() }
  }

  private func makeWindows(fadeIn: Bool) {
    for screen in NSScreen.screens {
      let window = OverlayWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
      window.setFrame(screen.frame, display: false)
      window.level = .screenSaver
      window.isOpaque = false
      window.backgroundColor = .clear
      window.hasShadow = false
      window.isReleasedWhenClosed = false
      window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

      // A frosted glass over the desktop, which still shows through.
      let glass = NSVisualEffectView(frame: NSRect(origin: .zero, size: screen.frame.size))
      glass.material = .fullScreenUI
      glass.blendingMode = .behindWindow
      glass.state = .active
      glass.autoresizingMask = [.width, .height]

      let view = TimesUpView(store: store, kind: kind, minutes: store.alertMinutes, shownAt: shownAt)
      let host = NSHostingView(rootView: view)
      host.frame = glass.bounds
      host.autoresizingMask = [.width, .height]
      glass.addSubview(host)
      window.contentView = glass

      if fadeIn && !Theme.reduceMotion {
        window.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
          context.duration = 0.26
          window.animator().alphaValue = 1
        }
      }
      windows.append(window)
    }
  }

  private func hide() {
    leaving.append(contentsOf: windows)
    windows = []
    if Theme.reduceMotion {
      removeLeaving()
    } else {
      let fading = leaving
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.2
        for window in fading { window.animator().alphaValue = 0 }
      }
      perform(#selector(removeLeaving), with: nil, afterDelay: 0.22)
    }
    if let app = previous, !app.isTerminated { app.activate(options: []) }
    previous = nil
  }

  @objc private func removeLeaving() {
    for window in leaving { window.orderOut(nil) }
    leaving = []
  }

  /// A display came or went: the screen is laid again over the new set.
  @objc private func screensChanged(_ note: Notification) {
    guard isShown else { return }
    for window in windows { window.orderOut(nil) }
    windows = []
    makeWindows(fadeIn: false)
    for window in windows { window.orderFrontRegardless() }
    windows.first?.makeKey()
  }

  /// Every key goes to the screen while it is up. Returns false only for
  /// command-key shortcuts, which are left to the app.
  func handleKey(_ event: NSEvent) -> Bool {
    if event.modifierFlags.contains(.command) { return false }
    guard armed else { return true }
    switch event.keyCode {
    case 53: store.dismissAlert()
    case 36, 76, 49: store.acceptAlert()
    default:
      let key = (event.charactersIgnoringModifiers ?? "").lowercased()
      if key == "5" || key == "+" {
        store.extendAlert(5)
      } else if key == "s" && kind == .focus {
        store.declineAlert()
      }
    }
    return true
  }
}

@MainActor
func activateApp() {
  if #available(macOS 14.0, *) {
    NSApp.activate()
  } else {
    NSApp.activate(ignoringOtherApps: true)
  }
}

@MainActor
struct TimesUpView: View {
  @ObservedObject var store: RipeStore
  /// Held from when the screen was made: the alert is cleared a moment
  /// before the screen goes, and the text should not change on the way out.
  let kind: Phase
  let minutes: Int
  let shownAt: Date

  private var afterFocus: Bool { kind == .focus }
  private var nextRunning: Bool { store.running }
  private var nextMinutes: Int { store.settings.minutes(afterFocus ? .rest : .focus) }
  private var resting: Bool { afterFocus && nextRunning }

  var body: some View {
    TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { context in
      screen(at: context.date)
    }
  }

  /// How far each piece has come in: they arrive one after another, top to
  /// bottom, each fading up into place.
  private func arrival(_ order: Int, _ elapsed: Double) -> (opacity: Double, lift: CGFloat) {
    if Theme.reduceMotion { return (1, 0) }
    let since = elapsed - Double(order + 1) * 0.06
    let opacity = Ease.outCubic(since / 0.22)
    let lift = CGFloat(12 * (1 - Ease.outCubic(since / 0.26)))
    return (since <= 0 ? 0 : opacity, since <= 0 ? 12 : lift)
  }

  private func screen(at date: Date) -> some View {
    let elapsed = date.timeIntervalSince(shownAt)
    let armed = elapsed >= AlertController.armDelay
    return GeometryReader { geometry in
      let size = geometry.size
      ZStack {
        vignette(size)
          .opacity(Theme.reduceMotion ? 1 : Ease.outCubic(elapsed / 0.26))
          .contentShape(Rectangle())
          .onTapGesture { if armed { store.dismissAlert() } }
        VStack(spacing: 14) {
          piece(0, elapsed) { emblem(at: date, elapsed: elapsed) }
          piece(1, elapsed) {
            Text(L.t(afterFocus ? "alert.focus.eyebrow" : "alert.break.eyebrow"))
              .font(Theme.font(13, .semibold))
              .tracking(2.5)
              .foregroundColor(Theme.accent)
          }
          piece(2, elapsed) {
            Text(L.t(afterFocus ? "alert.focus.title" : "alert.break.title"))
              .font(.system(size: 76, weight: .light, design: .rounded))
              .foregroundColor(Theme.fg)
              .lineLimit(1)
              .minimumScaleFactor(0.45)
          }
          piece(3, elapsed) {
            Text(L.tn(afterFocus ? "alert.focus.done" : "alert.break.done", minutes, L.number(minutes)))
              .font(Theme.font(20))
              .foregroundColor(Theme.dim)
              .lineSpacing(5)
          }
          piece(4, elapsed) {
            Text(nextLine)
              .font(.system(size: 24, weight: .regular, design: .rounded).monospacedDigit())
              .foregroundColor(Theme.fg)
              .padding(.top, 4)
              .padding(.bottom, 10)
          }
          piece(5, elapsed) {
            HStack(spacing: 12) {
              ChoiceButton(title: primaryTitle, primary: true, armed: armed) { store.acceptAlert() }
              ChoiceButton(title: L.t("alert.extend"), primary: false, armed: armed) { store.extendAlert(5) }
              if afterFocus {
                ChoiceButton(title: L.t("alert.focus.decline"), primary: false, armed: armed) { store.declineAlert() }
              }
            }
          }
          piece(6, elapsed) {
            Text(L.t(afterFocus ? "alert.focus.keys" : "alert.break.keys"))
              .font(Theme.font(12))
              .foregroundColor(Theme.fg.opacity(0.45))
              .padding(.top, 8)
          }
        }
        .multilineTextAlignment(.center)
        .frame(width: min(size.width - 64, 720))
      }
      .frame(width: size.width, height: size.height)
    }
  }

  private func piece<Content: View>(_ order: Int, _ elapsed: Double, @ViewBuilder _ content: () -> Content) -> some View {
    let state = arrival(order, elapsed)
    return content()
      .opacity(state.opacity)
      .offset(y: state.lift)
  }

  /// The shade is a vignette: lighter in the middle, where the message is
  /// and the desktop still shows through, and closing in towards the edges.
  private func vignette(_ size: CGSize) -> some View {
    let radius = (size.width * size.width + size.height * size.height).squareRoot() / 2
    return RadialGradient(
      gradient: Gradient(stops: [
        .init(color: Theme.shade.opacity(0.55), location: 0),
        .init(color: Theme.shade.opacity(0.64), location: 0.45),
        .init(color: Theme.shade.opacity(0.9), location: 1),
      ]),
      center: .center, startRadius: 0, endRadius: radius
    )
  }

  /// The tomato, ripe. While a break is counting down, a ring around it runs
  /// out with the break and a halo breathes slowly in and out: something to
  /// breathe along with, away from the work.
  private func emblem(at date: Date, elapsed: Double) -> some View {
    let cycle = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10)
    let breath = Theme.reduceMotion || !resting ? 0
      : cycle < 4 ? (1 - cos(Double.pi * cycle / 4)) / 2 : (1 + cos(Double.pi * (cycle - 4) / 6)) / 2
    let grown = Theme.reduceMotion ? 1 : 0.95 + 0.05 * Ease.outCubic((elapsed - 0.06) / 0.28)
    return ZStack {
      Circle()
        .fill(Theme.accent.opacity(0.10 + 0.08 * breath))
        .frame(width: 104, height: 104)
        .scaleEffect(0.92 + 0.26 * breath)
        .opacity(resting ? 1 : 0)
      RingView(remaining: 1 - store.progress(at: date.timeIntervalSince1970 * 1000),
               color: Theme.accent, track: Theme.fg.opacity(0.12), lineWidth: 3)
        .opacity(resting ? 1 : 0)
      TomatoView(level: 1, color: Theme.accent)
        .frame(width: 72, height: 72)
    }
    .frame(width: 132, height: 132)
    .scaleEffect(grown)
    .padding(.bottom, 10)
  }

  private var primaryTitle: String {
    if nextRunning { return L.t("alert.ok") }
    return L.t(afterFocus ? "alert.focus.accept" : "alert.break.accept")
  }

  /// What happens next: a break already counting down, or one on offer.
  private var nextLine: String {
    if nextRunning {
      return L.t(afterFocus ? "alert.focus.running" : "alert.break.running", store.clockText)
    }
    return L.tn(afterFocus ? "alert.focus.body" : "alert.break.body", nextMinutes, L.number(nextMinutes))
  }
}

@MainActor
struct ChoiceButton: View {
  let title: String
  let primary: Bool
  let armed: Bool
  let action: () -> Void

  // A plain State, not the @State macro: the macro's plugin comes only
  // with the full Xcode, and Ripe builds with the Command Line Tools.
  private let hoveringState = State(initialValue: false)
  private var hovering: Bool {
    get { hoveringState.wrappedValue }
    nonmutating set { hoveringState.wrappedValue = newValue }
  }

  var body: some View {
    Button {
      if armed { action() }
    } label: {
      Text(title)
        .font(Theme.font(15, primary ? .semibold : .regular))
        .foregroundColor(primary ? Theme.onAccent : Theme.fg)
        .padding(.horizontal, 24)
        .frame(height: 44)
        .background(
          Capsule()
            .fill(primary ? Theme.accent : Theme.fg.opacity(hovering ? 0.16 : 0.09))
            .brightness(primary && hovering ? 0.06 : 0)
        )
        .shadow(color: primary ? Theme.accent.opacity(0.35) : Color.clear, radius: 10, x: 0, y: 4)
        .contentShape(Capsule())
    }
    .buttonStyle(PressStyle())
    .opacity(armed ? 1 : 0.55)
    .animation(.easeOut(duration: 0.18), value: armed)
    .onHover { hovering = $0 }
  }
}
