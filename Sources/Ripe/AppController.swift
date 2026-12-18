import AppKit
import SwiftUI
import RipeCore

/// The menu bar icon and the panel it opens, the keyboard and the scroll
/// wheel while the panel is open, and the commands that come in from the
/// command line or a ripe:// link. All of the timer's state lives in
/// RipeStore; this only shows it and passes on what the user asks for.
@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSPopoverDelegate {
  let store: RipeStore
  let ui: PanelState
  let shortcut: GlobalShortcut

  private let statusItem: NSStatusItem
  private let popover: NSPopover
  private let alerts: AlertController
  private var monitors: [Any] = []
  private var iconStep = -1
  private var pulse: Timer?
  /// 0 still, 1 paused (resting dim, slowly coming up for air), 2 the last
  /// minute (a slow pulse says the end is near).
  private var pulseMode = 0
  private var scrollRemainder: CGFloat = 0
  /// When the panel last closed. A click on the icon closes a transient
  /// popover before the icon hears it, and must not open it again.
  private var closedAt = Date.distantPast
  private var settingsWindow: NSWindow?
  /// The requests from the command line already carried out.
  private var handled: Set<String> = []

  init(store: RipeStore) {
    self.store = store
    ui = PanelState()
    shortcut = GlobalShortcut()
    statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    popover = NSPopover()
    alerts = AlertController(store: store)
    super.init()
    store.app = self
    shortcut.onPress = { [weak self] in
      guard let self = self, !self.store.isQuitting else { return }
      self.store.toggle()
    }
    setUpStatusItem()
    setUpPopover()
    setUpMonitors()
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(remoteCommand(_:)), name: commandNotification, object: nil,
      suspensionBehavior: .deliverImmediately)
    storeDidChange()
  }

  // ---- the application

  func applicationDidFinishLaunching(_ notification: Notification) {
    // The first time, show where Ripe lives.
    if store.firstRun { perform(#selector(openPanelLater), with: nil, afterDelay: 0.4) }
  }

  /// Ripe opened again while it is running (from Finder or Spotlight).
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    openPanel()
    return false
  }

  /// ripe://panel, and with the user's say-so ripe://toggle, ripe://extend/5, …
  /// A link can come from any web page or app, so it is held to far less
  /// than the command line: see `linkCommands`.
  func application(_ application: NSApplication, open urls: [URL]) {
    if store.isQuitting { return }
    for url in urls where url.scheme?.lowercased() == "ripe" {
      var args: [String] = []
      if let host = url.host, !host.isEmpty { args.append(host) }
      args += url.pathComponents.filter { $0 != "/" }
      _ = run(args, from: .link)
    }
  }

  enum CommandSource {
    case commandLine, link
  }

  /// What a link may ask for once the user has allowed links to control the
  /// timer; without that, a link only opens the panel. Never settings, the
  /// sounds, Do Not Disturb, the time's-up screen, or quitting.
  static let linkCommands: Set<String> = ["toggle", "start", "pause", "skip", "reset", "phase", "extend"]

  /// Asked to quit: Do Not Disturb is handed back first, within five
  /// seconds, while the app stays responsive. AppKit waits for the answer.
  private var quitPending = false

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    // A second request while the first is still settling changes nothing:
    // the first one goes on and ends the app.
    if quitPending { return .terminateCancel }
    quitPending = true
    store.prepareForQuit(timeout: 5) {
      sender.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }

  func applicationWillTerminate(_ notification: Notification) {
    store.finishLocalShutdown()
  }

  // ---- the menu bar

  private func setUpStatusItem() {
    guard let button = statusItem.button else { return }
    button.target = self
    button.action = #selector(statusClicked(_:))
    button.sendAction(on: [.leftMouseDown, .rightMouseDown])
    button.imagePosition = .imageLeading
    button.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
    button.setAccessibilityTitle("Ripe")
  }

  /// Click for the panel; right-click (or Control-click) for the menu;
  /// middle-click (or Option-click) to skip.
  @objc private func statusClicked(_ sender: Any?) {
    let event = NSApp.currentEvent
    let flags = event?.modifierFlags ?? []
    if event?.type == .rightMouseDown || flags.contains(.control) {
      showMenu()
    } else if flags.contains(.option) {
      store.skip()
    } else {
      togglePanel()
    }
  }

  /// Everything the icon shows follows the store: the tomato ripens as the
  /// session runs, with the countdown beside it.
  func storeDidChange() {
    storeDidTick()
    alerts.sync()
  }

  func storeDidTick() {
    guard let button = statusItem.button else { return }
    let level = store.idle ? 1 : store.progress
    let step = Int((level * 32).rounded())
    if step != iconStep {
      iconStep = step
      button.image = TomatoPath.menuBarImage(level: Double(step) / 32)
    }
    let clock = store.idle ? "" : " " + store.clockText
    let title = store.dndUncertain ? " ⚠︎" + clock : clock
    if button.title != title { button.title = title }
    button.toolTip = popover.isShown ? nil : L.t(store.dndUncertain ? "dnd.unknown.title" : "tooltip")
    updatePulse()
  }

  private func updatePulse() {
    let mode = store.paused ? 1 : (store.running && store.remainingMs <= 60000 ? 2 : 0)
    guard mode != pulseMode else { return }
    pulseMode = mode
    pulse?.invalidate()
    pulse = nil
    setIconAlpha(mode == 1 ? 0.45 : 1, over: 0.3)
    guard mode != 0, !Theme.reduceMotion else { return }
    let timer = Timer(timeInterval: mode == 1 ? 1.4 : 0.9, target: self, selector: #selector(pulseStep),
                      userInfo: nil, repeats: true)
    RunLoop.main.add(timer, forMode: .common)
    pulse = timer
  }

  @objc private func pulseStep() {
    guard let button = statusItem.button else { return }
    setIconAlpha(button.alphaValue < 0.7 ? 1 : 0.45, over: pulseMode == 1 ? 0.7 : 0.9)
  }

  private func setIconAlpha(_ alpha: CGFloat, over seconds: TimeInterval) {
    guard let button = statusItem.button else { return }
    NSAnimationContext.runAnimationGroup { context in
      context.duration = seconds
      button.animator().alphaValue = alpha
    }
  }

  // ---- the menu

  /// The right-click menu: what the timer can do now, and the app itself.
  private func showMenu() {
    let menu = NSMenu()
    menu.autoenablesItems = false
    if store.dndUncertain {
      item(L.t("dnd.unknown.title"), #selector(menuOptions), in: menu)
      menu.addItem(.separator())
    }
    let toggle = store.running ? "action.pause" : store.paused ? "action.resume" : "action.start"
    let start = item(L.t(toggle), #selector(menuToggle), in: menu)
    if let combo = shortcut.combo { start.toolTip = combo.label }
    item(L.t("action.skip." + store.phase.rawValue), #selector(menuSkip), in: menu)
    item(L.t("action.reset"), #selector(menuReset), in: menu).isEnabled = !store.idle
    if store.soundsAvailable {
      menu.addItem(.separator())
      item(L.t(store.audible ? "sounds.stop" : "sounds.play"), #selector(menuSounds), in: menu)
    }
    menu.addItem(.separator())
    item(L.t("menu.open"), #selector(menuOpen), in: menu)
    item(L.t("menu.settings"), #selector(menuOptions), in: menu).keyEquivalent = ","
    item(L.t("menu.about"), #selector(menuAbout), in: menu)
    menu.addItem(.separator())
    item(L.t("action.quit"), #selector(quit), in: menu).keyEquivalent = "q"

    if popover.isShown { closePanel() }
    statusItem.menu = menu
    statusItem.button?.performClick(nil)
    statusItem.menu = nil
  }

  @discardableResult
  private func item(_ title: String, _ action: Selector, in menu: NSMenu) -> NSMenuItem {
    let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
    entry.target = self
    menu.addItem(entry)
    return entry
  }

  @objc private func menuToggle() { store.toggle() }
  @objc private func menuSkip() { store.skip() }
  @objc private func menuReset() { store.reset() }
  @objc private func menuSounds() { store.toggleAmbient() }
  @objc private func menuOpen() { openPanel() }

  @objc private func menuOptions() { openSettings() }
  @objc private func menuAbout() { showAbout() }

  func showAbout() {
    if popover.isShown { closePanel() }
    activateApp()
    NSApp.orderFrontStandardAboutPanel(options: [.credits: Credits.text()])
  }

  // ---- settings

  /// The Settings window, made the first time it is asked for.
  func openSettings() {
    if popover.isShown { closePanel() }
    if settingsWindow == nil {
      let host = NSHostingController(rootView: SettingsView(store: store, shortcut: shortcut))
      let window = NSWindow(contentViewController: host)
      window.title = L.t("settings.title")
      window.styleMask = [.titled, .closable]
      window.isReleasedWhenClosed = false
      window.setContentSize(NSSize(width: 460, height: 560))
      window.center()
      NotificationCenter.default.addObserver(
        self, selector: #selector(settingsClosed(_:)), name: NSWindow.willCloseNotification, object: window)
      settingsWindow = window
    }
    activateApp()
    settingsWindow?.makeKeyAndOrderFront(nil)
  }

  @objc private func settingsClosed(_ note: Notification) {
    shortcut.stopRecording()
  }

  // ---- the panel

  private func setUpPopover() {
    popover.behavior = .transient
    popover.animates = !Theme.reduceMotion
    popover.delegate = self
    let actions = PanelActions(
      settings: { [weak self] in self?.openSettings() },
      about: { [weak self] in self?.showAbout() },
      quit: { NSApp.terminate(nil) })
    let host = NSHostingController(rootView: PanelView(store: store, ui: ui, actions: actions))
    host.sizingOptions = [.preferredContentSize]
    popover.contentViewController = host
  }

  func togglePanel() {
    if popover.isShown {
      closePanel()
    } else if Date().timeIntervalSince(closedAt) > 0.25 {
      openPanel()
    }
  }

  func openPanel() {
    guard !popover.isShown, let button = statusItem.button else { return }
    activateApp()
    popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    clearFocus()
    // SwiftUI can hand the minutes field the keyboard once it has laid the
    // panel out, so look again a moment later.
    perform(#selector(clearFocus), with: nil, afterDelay: 0.05)
    storeDidTick()
  }

  /// The panel opens with no field taking the keyboard, so every key goes
  /// to the panel. E (or a click) puts the cursor in the minutes field.
  @objc private func clearFocus() {
    guard let window = panelWindow else { return }
    window.makeKey()
    if window.firstResponder is NSText || window.firstResponder is NSTextField {
      window.makeFirstResponder(nil)
    }
  }

  func popoverDidShow(_ notification: Notification) {
    clearFocus()
  }

  @objc private func openPanelLater() {
    openPanel()
  }

  func closePanel() {
    popover.performClose(nil)
  }

  func popoverDidClose(_ notification: Notification) {
    closedAt = Date()
    shortcut.stopRecording()
    ui.reset()
    storeDidTick()
  }

  private var panelWindow: NSWindow? { popover.contentViewController?.view.window }

  // ---- keys and the scroll wheel

  private func setUpMonitors() {
    if let keys = NSEvent.addLocalMonitorForEvents(matching: [.keyDown], handler: { [weak self] event in
      guard let self = self else { return event }
      return self.handleKey(event) ? nil : event
    }) {
      monitors.append(keys)
    }
    if let scroll = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel], handler: { [weak self] event in
      guard let self = self else { return event }
      return self.handleScroll(event) ? nil : event
    }) {
      monitors.append(scroll)
    }
    // The middle button over the menu bar icon skips.
    if let middle = NSEvent.addLocalMonitorForEvents(matching: [.otherMouseDown], handler: { [weak self] event in
      guard event.buttonNumber == 2, let self = self, let button = self.statusItem.button,
            event.window === button.window else { return event }
      self.store.skip()
      return nil
    }) {
      monitors.append(middle)
    }
  }

  private func handleKey(_ event: NSEvent) -> Bool {
    if alerts.isShown { return alerts.handleKey(event) }
    // Typing a new global shortcut in the settings.
    if shortcut.recording { return shortcut.record(event) }
    if let settings = settingsWindow, event.window === settings {
      guard event.modifierFlags.contains(.command) else { return false }
      switch (event.charactersIgnoringModifiers ?? "").lowercased() {
      case "w": settings.performClose(nil)
      case "q": NSApp.terminate(nil)
      default: return false
      }
      return true
    }
    guard popover.isShown, let window = panelWindow, event.window === window else { return false }

    let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
    let key = (event.charactersIgnoringModifiers ?? "").lowercased()
    if flags.contains(.command) {
      switch key {
      case "q": NSApp.terminate(nil)
      case "w": closePanel()
      case ",": openSettings()
      default: return false
      }
      return true
    }
    if flags.contains(.control) || flags.contains(.option) { return false }
    // Typing into the minutes field or a mix name.
    if window.firstResponder is NSText { return false }

    // A few keys, the Mac way: everything else is a click away.
    switch event.keyCode {
    case 53: closePanel()
    case 49, 36, 76: store.toggle()
    case 123: store.nudge(-1)
    case 124: store.nudge(1)
    case 126: store.nudge(5)
    case 125: store.nudge(-5)
    default:
      switch key {
      case "r": store.reset()
      case "e": ui.editMinutes()
      default: return false
      }
    }
    return true
  }

  /// Scrolling over the minutes, the volume, or a sound's tile turns it up
  /// or down, a notch at a time.
  private func handleScroll(_ event: NSEvent) -> Bool {
    guard popover.isShown, let window = panelWindow, event.window === window,
          let view = popover.contentViewController?.view else { return false }
    var point = view.convert(event.locationInWindow, from: nil)
    if !view.isFlipped { point.y = view.bounds.height - point.y }
    guard let region = ui.region(at: point) else { return false }

    var steps = 0
    if event.hasPreciseScrollingDeltas {
      scrollRemainder += event.scrollingDeltaY
      steps = Int(scrollRemainder / 24)
      scrollRemainder -= CGFloat(steps) * 24
    } else if event.scrollingDeltaY != 0 {
      steps = event.scrollingDeltaY > 0 ? 1 : -1
    }
    guard steps != 0 else { return true }

    if region == "stepper" {
      store.nudge(steps)
    } else if region == "master" {
      store.setMaster(max(0, min(1, store.settings.master + 0.05 * Double(steps))))
    } else if region.hasPrefix("tile:") {
      let id = String(region.dropFirst(5))
      store.setSoundLevel(id, max(0.05, min(1, store.settings.level(id) + 0.05 * Double(steps))))
    }
    return true
  }

  // ---- commands

  /// A request from the `ripe` command, or any app in this login session.
  /// Only a request to bring Ripe forward is always answered; everything
  /// else needs "Allow the ripe command and other apps to control Ripe".
  @objc nonisolated private func remoteCommand(_ note: Notification) {
    guard let payload = note.object as? String, payload.utf8.count <= 16_384,
          let message = (try? JSONSerialization.jsonObject(with: Data(payload.utf8))) as? [String: Any],
          let token = message["token"] as? String,
          let requestID = UUID(uuidString: token),
          let args = message["args"] as? [String], args.count <= 16
    else { return }
    Task { @MainActor in
      // A request delivered twice is carried out once.
      let key = requestID.uuidString
      if self.handled.contains(key) { return }
      self.handled.insert(key)
      if self.handled.count > 64 { self.handled = [key] }
      let output: String
      if self.store.isQuitting {
        output = "error: Ripe is quitting"
      } else if args == ["reopen"] {
        self.openPanel()
        output = ""
      } else if UserDefaults.standard.bool(forKey: localAutomationKey) {
        output = self.run(args, from: .commandLine)
      } else {
        output = "error: the ripe command is turned off. Turn on “\(L.t("option.localAutomation"))” in Ripe’s Settings."
      }
      DistributedNotificationCenter.default().postNotificationName(
        replyNotification, object: token, userInfo: ["output": output], deliverImmediately: true)
    }
  }

  func run(_ args: [String], from source: CommandSource = .commandLine) -> String {
    guard let command = args.first?.lowercased() else { return "error: no command (try: ripe help)" }
    let rest = Array(args.dropFirst())

    if source == .link && command != "panel" {
      guard store.linksControl, AppController.linkCommands.contains(command) else {
        return "error: links may not \(command)"
      }
    }

    func phase(_ at: Int) -> Phase? {
      at < rest.count ? Phase(rawValue: rest[at].lowercased()) : nil
    }
    func number(_ at: Int) -> Double? {
      guard at < rest.count, let value = Double(rest[at]), value.isFinite else { return nil }
      return max(-100_000, min(100_000, value))
    }
    func onOff(_ at: Int) -> Bool? {
      guard at < rest.count else { return nil }
      switch rest[at].lowercased() {
      case "on", "true", "1": return true
      case "off", "false", "0": return false
      default: return nil
      }
    }
    let wrong = "error: \(command) needs other arguments (try: ripe help)"
    // Every command takes an exact number of arguments, and nothing changes
    // unless all of them are understood.
    let counts: [String: Int] = [
      "panel": 0, "toggle": 0, "start": 0, "pause": 0, "skip": 0, "reset": 0, "phase": 1, "minutes": 2,
      "extend": 1, "option": 2, "sounds": 0, "sound": 1, "volume": 1, "timesup": 1, "dismiss": 0,
      "status": 0, "quit": 0,
    ]
    if let count = counts[command], rest.count != count { return wrong }

    switch command {
    // A link always opens the panel; the command toggles it.
    case "panel": if source == .link { openPanel() } else { togglePanel() }
    case "toggle": store.toggle()
    case "start": store.start()
    case "pause": store.pause()
    case "skip": store.skip()
    case "reset": store.reset()
    case "phase":
      guard let next = phase(0) else { return wrong }
      store.selectPhase(next)
    case "minutes":
      // A saved length is a whole number of minutes within the phase's limits.
      guard let which = phase(0), let minutes = Int(rest[1]),
            let limits = Model.limits[which], limits.contains(minutes) else { return wrong }
      store.setMinutes(which, minutes)
    case "extend":
      guard let count = number(0) else { return wrong }
      store.extend(count)
    case "mix":
      let name = rest.joined(separator: " ")
      guard !rest.isEmpty else { return wrong }
      guard Model.mixIndex(store.settings.mixes, name) != nil else { return "error: no saved mix is called \(name)" }
      store.loadMix(name)
    case "option":
      guard let flag = Flag(rawValue: rest[0]), let on = onOff(1) else { return wrong }
      store.setFlag(flag, on)
    case "sounds": store.toggleAmbient()
    case "sound":
      guard Model.sounds.contains(rest[0]) else { return wrong }
      store.toggleSound(rest[0])
    case "volume":
      guard let percent = number(0), percent >= 0, percent <= 100 else { return wrong }
      store.setMaster(percent / 100)
    case "timesup":
      guard let kind = phase(0) else { return wrong }
      store.showAlert(kind)
    case "dismiss": store.dismissAlert()
    case "status": return store.statusJson()
    case "quit": perform(#selector(quit), with: nil, afterDelay: 0.1)
    default: return "error: unknown command \(command) (try: ripe help)"
    }
    return ""
  }

  @objc private func quit() {
    NSApp.terminate(nil)
  }
}
