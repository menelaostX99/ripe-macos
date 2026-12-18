import AppKit
import AVFoundation
import IOKit.pwr_mgt
import ServiceManagement
@preconcurrency import UserNotifications
import RipeCore

/// The names of the two shortcuts that switch Do Not Disturb, which macOS
/// lets no app do by itself.
let focusOnShortcut = "Ripe Focus On"
let focusOffShortcut = "Ripe Focus Off"

/// The timer itself: one instance for the whole app, so a session keeps
/// counting (and its sounds keep playing) with the panel closed. A port of
/// the plugin's RipeStore.qml; the rules it applies live in RipeCore.
@MainActor
final class RipeStore: NSObject, ObservableObject {
  weak var app: AppController?

  // ---- settings (what the user chose) and the timer (where it is)
  @Published private(set) var settings = RipeSettings()
  @Published private(set) var timer = RipeTimer.idle(.focus)
  /// Moves on each second while a session runs; the clock derives from it.
  @Published private(set) var now = Date.ms

  /// Which phase just ran out, nil when nothing is waiting to be
  /// acknowledged. The time's-up screen is up for as long as this is set.
  @Published private(set) var alert: Phase?
  @Published private(set) var alertMinutes = 0
  /// Goes up each time a time's-up screen is called for, so one that is
  /// still on screen from the phase before is replaced, not left standing.
  @Published private(set) var alertID = 0
  /// A time's-up screen waiting for the lock screen to go away.
  private var heldAlert: Phase?
  private var heldAlertMinutes = 0

  /// When a session last began from rest, and a phase last ran out: the
  /// panel marks both moments.
  @Published private(set) var startedAt: Date?
  @Published private(set) var finishedAt: Date?

  // ---- sounds
  let soundsAvailable: Bool
  /// Listening without a timer: the play button in the panel.
  @Published private(set) var ambient = false
  @Published private(set) var muted = false
  @Published private(set) var soundError: String?

  // ---- quiet and awake
  /// Whether the two Do Not Disturb shortcuts exist; nil until checked.
  @Published private(set) var focusShortcuts: Bool?
  @Published private(set) var launchAtLogin = false
  /// Whether ripe:// links may start, pause, skip and the like. Off unless
  /// the user turns it on: a link can come from any web page.
  @Published private(set) var linksControl = UserDefaults.standard.bool(forKey: "links.control")
  /// No settings file was there: Ripe has never run on this Mac.
  private(set) var firstRun = false
  /// Do Not Disturb was switched on by Ripe and is Ripe's to switch off:
  /// true only once the shortcut that switches it on has run and succeeded.
  private var heldDnd = false
  /// A shortcut is running; the next waits for it.
  private var dndBusy = false
  /// The switch (on or off) whose shortcut last failed, so it is not run
  /// again and again; cleared when a shortcut works or the wish changes.
  private var dndFailed: Bool?
  private let shortcutQueue = DispatchQueue(label: "ripe.shortcuts", qos: .userInitiated)
  private var awake: IOPMAssertionID?
  private var activity: NSObjectProtocol?

  private let sound: SoundEngine
  private var ticker: Timer?
  private var saver: Timer?
  private var lockWatch: Timer?
  private var chime: AVAudioPlayer?

  init(soundsDirectory: URL) {
    sound = SoundEngine(directory: soundsDirectory)
    soundsAvailable = sound.available
    super.init()
    sound.failed = { [weak self] id in self?.soundError = id }
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(didWake(_:)), name: NSWorkspace.didWakeNotification, object: nil)
    load()
  }

  // ---- derived

  var phase: Phase { timer.phase }
  var running: Bool { timer.status == .running }
  var paused: Bool { timer.status == .paused }
  var idle: Bool { timer.status == .idle }
  var focusing: Bool { running && phase == .focus }

  /// The length of the session on the clock, which "+5" may have moved
  /// away from the saved length of its phase.
  var sessionMinutes: Int {
    idle ? settings.minutes(phase) : max(1, Int((timer.plannedMs / 60000).rounded()))
  }

  var totalMs: Double { idle ? Model.phaseMs(settings, phase) : max(1, timer.plannedMs) }

  func remainingMs(at time: Double) -> Double { Model.remaining(timer, settings, time) }
  var remainingMs: Double { remainingMs(at: now) }

  func progress(at time: Double) -> Double {
    idle ? 0 : max(0, min(1, 1 - remainingMs(at: time) / totalMs))
  }
  var progress: Double { progress(at: now) }

  var clockText: String { Model.clock(remainingMs) }

  var audible: Bool {
    soundsAvailable && !settings.active.isEmpty && !muted
      && (ambient || (settings.soundsWithFocus && phase == .focus && running))
  }

  var currentMix: Int? { Model.currentMix(settings) }

  func soundActive(_ id: String) -> Bool { settings.active.contains(id) }

  var wantDnd: Bool { settings.focusDnd && focusing }
  var wantAwake: Bool { settings.keepAwake && focusing }

  // ---- settings

  func update(_ change: (inout RipeSettings) -> Void) {
    var next = settings
    change(&next)
    replace(next)
  }

  private func replace(_ next: RipeSettings) {
    settings = Model.sanitize(next)
    scheduleSave()
    syncSession()
    refreshSound()
    app?.storeDidChange()
  }

  /// The saved length of a phase: what the next session of it will run for.
  func setMinutes(_ phase: Phase, _ minutes: Int) {
    update { $0.setMinutes(minutes, for: phase) }
  }

  /// Lengthen or shorten the session on the clock, this once.
  func extend(_ minutes: Double) {
    var delta = minutes * 60000
    // The same ceiling as the saved length: 180 minutes of focus, 60 of break.
    let ceiling = Double(Model.limits[phase]?.upperBound ?? 180) * 60000
    if delta > 0 { delta = max(0, min(delta, ceiling - timer.plannedMs)) }
    applyTimer(Model.adjust(timer, delta, Date.ms))
  }

  /// Every length control in the panel: at rest it sets the saved length,
  /// and during a session it moves that session only.
  func setLength(_ minutes: Int) {
    if idle {
      setMinutes(phase, minutes)
    } else {
      extend(Double(Model.clampMinutes(minutes, phase)) - timer.plannedMs / 60000)
    }
  }

  func nudge(_ minutes: Int) {
    if idle { setMinutes(phase, settings.minutes(phase) + minutes) } else { extend(Double(minutes)) }
  }

  func setFlag(_ flag: Flag, _ on: Bool) {
    update { $0[flag] = on }
    if flag == .focusDnd && on { checkShortcuts() }
  }

  func setMaster(_ volume: Double) {
    update { $0.master = volume }
  }

  func toggleSound(_ id: String) {
    update { settings in
      if let at = settings.active.firstIndex(of: id) {
        settings.active.remove(at: at)
      } else {
        settings.active.append(id)
      }
    }
  }

  func setSoundLevel(_ id: String, _ level: Double) {
    update { settings in
      settings.levels[id] = level
      if !settings.active.contains(id) { settings.active.append(id) }
    }
  }

  func saveMix(_ name: String) { replace(Model.withMix(settings, name)) }
  func loadMix(_ name: String) { replace(Model.withMixLoaded(settings, name)) }
  func deleteMix(_ name: String) { replace(Model.withoutMix(settings, name)) }

  /// Step through the saved mixes, one key press each.
  func nextMix() {
    let mixes = settings.mixes
    guard !mixes.isEmpty else { return }
    loadMix(mixes[((currentMix ?? -1) + 1) % mixes.count].name)
  }

  /// The panel's play button: start or stop the mix right now, whatever the
  /// timer is doing. Stopping during a focus session only silences that
  /// session; the next one brings the sounds back.
  func toggleAmbient() {
    guard soundsAvailable else { return }
    if audible {
      ambient = false
      if audible { muted = true }
    } else {
      // With nothing picked the button would do nothing; start with rain.
      if settings.active.isEmpty { update { $0.active = ["rain"] } }
      muted = false
      if !audible { ambient = true }
    }
    refreshSound()
    app?.storeDidChange()
  }

  func setLinksControl(_ on: Bool) {
    linksControl = on
    UserDefaults.standard.set(on, forKey: "links.control")
  }

  func setLaunchAtLogin(_ on: Bool) {
    do {
      if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    } catch {
      NSLog("Ripe: could not change the login item: \(error.localizedDescription)")
    }
    launchAtLogin = SMAppService.mainApp.status == .enabled
  }

  // ---- the timer

  private func applyTimer(_ next: RipeTimer) {
    timer = next
    tick()
    syncSession()
    refreshSound()
    saveState()
    app?.storeDidChange()
  }

  /// Wakes just after each whole second, so the clock's seconds turn over
  /// evenly instead of whenever a coarser timer happens to land.
  @objc private func tick() {
    ticker?.invalidate()
    ticker = nil
    now = Date.ms
    guard running else { return }
    if now >= timer.endsAt {
      finish()
      return
    }
    let wait = (timer.endsAt - now - 1).truncatingRemainder(dividingBy: 1000) + 6
    let next = Timer(timeInterval: wait / 1000, target: self, selector: #selector(tick), userInfo: nil, repeats: false)
    next.tolerance = 0.01
    RunLoop.main.add(next, forMode: .common)
    ticker = next
    app?.storeDidTick()
  }

  @objc private func didWake(_ note: Notification) {
    tick()
  }

  func start() {
    if running { return }
    let fresh = idle
    alert = nil
    heldAlert = nil
    if fresh {
      muted = false
      // Set first, so the dial's very first running frame is the wind-up.
      startedAt = Date()
    }
    applyTimer(Model.begin(timer, settings, Date.ms))
  }

  func pause() {
    applyTimer(Model.pause(timer, Date.ms))
  }

  func toggle() {
    if running { pause() } else { start() }
  }

  /// Back to the start of the current phase.
  func reset() {
    alert = nil
    heldAlert = nil
    applyTimer(.idle(phase))
  }

  /// Jump to a phase, e.g. straight to a break.
  func selectPhase(_ next: Phase) {
    if next == phase && idle { return }
    alert = nil
    heldAlert = nil
    applyTimer(Model.select(timer, next))
  }

  /// Leave the current phase early and line up the other one.
  func skip() {
    selectPhase(phase.other)
  }

  /// The phase ran out.
  private func finish() {
    let result = Model.finish(timer, settings, Date.ms)
    if result.auto { muted = false }
    applyTimer(result.timer)
    finishedAt = Date()
    if settings.chime { playChime() }
    if settings.overlay {
      present(result.finished, minutes: result.minutes)
    } else {
      alert = nil
      heldAlert = nil
      announce(result.finished)
    }
    app?.storeDidChange()
  }

  /// Calls for the time's-up screen for `kind`, in place of any that is up.
  /// Over the lock screen it would take the keys meant for the password, so
  /// there it waits until the desktop is back.
  private func present(_ kind: Phase, minutes: Int) {
    if screenLocked() {
      alert = nil
      heldAlertMinutes = minutes
      heldAlert = kind
      watchLock()
    } else {
      heldAlert = nil
      alertMinutes = minutes
      alertID += 1
      alert = kind
    }
  }

  private func watchLock() {
    lockWatch?.invalidate()
    let watch = Timer(timeInterval: 1, target: self, selector: #selector(checkLock), userInfo: nil, repeats: true)
    RunLoop.main.add(watch, forMode: .common)
    lockWatch = watch
  }

  @objc private func checkLock() {
    guard let held = heldAlert else {
      lockWatch?.invalidate()
      lockWatch = nil
      return
    }
    if screenLocked() { return }
    lockWatch?.invalidate()
    lockWatch = nil
    present(held, minutes: heldAlertMinutes)
    app?.storeDidChange()
  }

  private func screenLocked() -> Bool {
    guard let info = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
    return info["CGSSessionScreenIsLocked"] as? Bool == true
  }

  // ---- the time's-up screen

  func showAlert(_ kind: Phase) {
    present(kind, minutes: settings.minutes(kind))
    app?.storeDidChange()
  }

  func dismissAlert() {
    alert = nil
    heldAlert = nil
    app?.storeDidChange()
  }

  /// The main button: get on with whatever comes next.
  func acceptAlert() {
    alert = nil
    if !running { start() }
    app?.storeDidChange()
  }

  /// Not done yet: a few more minutes of the phase that just ended.
  func extendAlert(_ minutes: Int) {
    guard let kind = alert else { return }
    alert = nil
    heldAlert = nil
    muted = false
    applyTimer(Model.begin(.idle(kind), settings, Date.ms, ms: Double(max(1, minutes)) * 60000))
  }

  /// After focus: no break, straight back to work.
  func declineAlert() {
    let kind = alert
    alert = nil
    heldAlert = nil
    if kind == .focus {
      applyTimer(.idle(.focus))
    } else {
      app?.storeDidChange()
    }
  }

  // ---- sounds

  private func refreshSound() {
    var wanted: [String: Float] = [:]
    if audible {
      for id in settings.active { wanted[id] = Float(settings.master * settings.level(id)) }
    }
    sound.update(wanted)
  }

  private func playChime() {
    guard let url = Bundle.main.url(forResource: "chime", withExtension: "wav") else { return }
    chime = try? AVAudioPlayer(contentsOf: url)
    chime?.volume = 0.6
    chime?.play()
  }

  // ---- quiet and awake
  //
  // While a focus session runs, Ripe can silence notifications and keep the
  // display from sleeping. Keeping awake is a power assertion of Ripe's own,
  // released the moment focus ends (or Ripe quits). Do Not Disturb has no
  // API, so Ripe runs two shortcuts the user makes in the Shortcuts app;
  // `heldDnd` remembers, across a restart, that it is Ripe's to turn off.

  private func syncSession() {
    if dndFailed != nil && dndFailed != wantDnd { dndFailed = nil }
    if !dndBusy && wantDnd != heldDnd && dndFailed != wantDnd {
      if !wantDnd || focusShortcuts == true { switchDnd(wantDnd) }
    }

    if wantAwake && awake == nil {
      var id = IOPMAssertionID(0)
      let made = IOPMAssertionCreateWithName(
        kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
        IOPMAssertionLevel(kIOPMAssertionLevelOn),
        "Ripe focus session" as CFString,
        &id)
      if made == kIOReturnSuccess { awake = id }
    } else if !wantAwake, let id = awake {
      IOPMAssertionRelease(id)
      awake = nil
    }

    // A running clock must not be napped: macOS would let its timers drift.
    if running && activity == nil {
      activity = ProcessInfo.processInfo.beginActivity(
        options: [.userInitiatedAllowingIdleSystemSleep], reason: "A Ripe session is running")
    } else if !running, let current = activity {
      ProcessInfo.processInfo.endActivity(current)
      activity = nil
    }
  }

  /// Runs the shortcut that switches Do Not Disturb on or off, off the main
  /// thread and after any that is already running. `heldDnd` changes only
  /// when the shortcut reports success.
  private func switchDnd(_ on: Bool) {
    dndBusy = true
    let store = self
    let name = on ? focusOnShortcut : focusOffShortcut
    shortcutQueue.async {
      let worked = runShortcutsTool(["run", name], capture: false, timeout: 20).ok
      Task { @MainActor in store.dndSwitched(on, worked: worked) }
    }
  }

  private func dndSwitched(_ on: Bool, worked: Bool) {
    dndBusy = false
    if worked {
      heldDnd = on
      dndFailed = nil
      saveState()
    } else {
      dndFailed = on
      NSLog("Ripe: the shortcut that turns Do Not Disturb \(on ? "on" : "off") did not succeed")
    }
    // The wish may have changed while the shortcut ran.
    syncSession()
    app?.storeDidChange()
  }

  /// Looks for the two shortcuts in the background.
  func checkShortcuts() {
    let store = self
    shortcutQueue.async {
      let listed = runShortcutsTool(["list"], capture: true, timeout: 20)
      let names = listed.output
        .split(whereSeparator: \.isNewline)
        .map { $0.trimmingCharacters(in: .whitespaces) }
      let found = listed.ok && names.contains(focusOnShortcut) && names.contains(focusOffShortcut)
      Task { @MainActor in store.shortcutsChecked(found) }
    }
  }

  private func shortcutsChecked(_ ready: Bool) {
    focusShortcuts = ready
    syncSession()
  }

  // ---- notifications, for when the full-screen message is turned off

  private func notify(_ title: String, _ body: String) {
    guard Bundle.main.bundleIdentifier != nil else { return }
    let center = UNUserNotificationCenter.current()
    center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
      guard granted else { return }
      let content = UNMutableNotificationContent()
      content.title = title
      content.body = body
      center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil), withCompletionHandler: nil)
    }
  }

  private func announce(_ finished: Phase) {
    let title = L.t(finished == .focus ? "alert.focus.title" : "alert.break.title")
    let next = settings.minutes(phase)
    let body = L.tn(finished == .focus ? "alert.focus.body" : "alert.break.body", next, L.number(next))
    notify(title, body)
  }

  /// A session ran out while Ripe was not running (a restart, a crash, a
  /// reboot). It is too late to ring, but not to say so.
  private func announceMissed(_ missed: Missed) {
    let body = L.tn("missed." + missed.phase.rawValue, missed.minutes, L.number(missed.minutes), L.time(missed.endedAt))
    notify(L.t("missed.title"), body)
  }

  // ---- status, for the command line

  func statusJson() -> String {
    let status: [String: Any] = [
      "phase": phase.rawValue,
      "status": timer.status.rawValue,
      "remaining": Int((remainingMs(at: Date.ms) / 1000).rounded(.up)),
      "minutes": sessionMinutes,
      "alert": alert?.rawValue ?? "",
      "sounds": audible,
      "mix": settings.active,
      "volume": Int((settings.master * 100).rounded()),
      // What Ripe has actually done, not merely what the options ask for.
      "quiet": heldDnd,
      "awake": awake != nil,
    ]
    guard let data = try? JSONSerialization.data(withJSONObject: status, options: [.sortedKeys]) else { return "{}" }
    return String(decoding: data, as: UTF8.self)
  }

  // ---- persistence

  private func load() {
    firstRun = !FileManager.default.fileExists(atPath: Paths.settings.path)
    settings = Model.sanitizeSettings(readJSON(Paths.settings))
    if firstRun { writeSettings() }
    let raw = readJSON(Paths.state)
    heldDnd = Model.sanitizeState(raw).heldDnd
    let restored = Model.restore(raw, Date.ms)
    launchAtLogin = SMAppService.mainApp.status == .enabled
    applyTimer(restored.timer)
    if let missed = restored.missed { announceMissed(missed) }
    if settings.focusDnd || heldDnd { checkShortcuts() }
  }

  /// Dragging a volume changes the settings many times a second; the file
  /// is written once the changes stop.
  private func scheduleSave() {
    saver?.invalidate()
    let next = Timer(timeInterval: 0.3, target: self, selector: #selector(writeSettings), userInfo: nil, repeats: false)
    RunLoop.main.add(next, forMode: .common)
    saver = next
  }

  @objc private func writeSettings() {
    saver?.invalidate()
    saver = nil
    writeJSON(settings.json, to: Paths.settings)
  }

  private func saveState() {
    writeJSON([
      "phase": timer.phase.rawValue,
      "status": timer.status.rawValue,
      "endsAt": timer.endsAt,
      "remainingMs": timer.remainingMs,
      "plannedMs": timer.plannedMs,
      "heldDnd": heldDnd,
      "heldAwake": false,
    ] as [String: Any], to: Paths.state)
  }

  /// Ripe is quitting: write what is pending and let go of the speakers.
  func shutDown() {
    if saver != nil { writeSettings() }
    // Do Not Disturb is handed back before Ripe goes: nothing would be left
    // running to switch it off. A shortcut still in flight is waited for.
    shortcutQueue.sync {}
    if heldDnd || dndBusy {
      if runShortcutsTool(["run", focusOffShortcut], capture: false, timeout: 8).ok { heldDnd = false }
    }
    saveState()
    sound.stopAll()
    if let id = awake {
      IOPMAssertionRelease(id)
      awake = nil
    }
  }
}

/// Runs /usr/bin/shortcuts and waits for it, for at most `timeout` seconds.
/// `ok` is true only when it ran and exited with success.
private func runShortcutsTool(_ arguments: [String], capture: Bool, timeout: TimeInterval) -> (ok: Bool, output: String) {
  let process = Process()
  process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
  process.arguments = arguments
  let pipe = Pipe()
  process.standardOutput = capture ? pipe : FileHandle.nullDevice
  process.standardError = FileHandle.nullDevice
  let finished = DispatchSemaphore(value: 0)
  process.terminationHandler = { _ in finished.signal() }
  do {
    try process.run()
  } catch {
    return (false, "")
  }
  var output = ""
  if capture {
    output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
  }
  if finished.wait(timeout: .now() + timeout) == .timedOut {
    process.terminate()
    return (false, output)
  }
  return (process.terminationStatus == 0, output)
}

private func readJSON(_ url: URL) -> Any? {
  guard let data = try? Data(contentsOf: url) else { return nil }
  return try? JSONSerialization.jsonObject(with: data)
}

private func writeJSON(_ object: Any, to url: URL) {
  guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) else { return }
  do {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try (data + Data("\n".utf8)).write(to: url, options: .atomic)
  } catch {
    NSLog("Ripe: could not write \(url.path): \(error.localizedDescription)")
  }
}
