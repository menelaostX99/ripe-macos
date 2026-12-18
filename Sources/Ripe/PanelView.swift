import AppKit
import SwiftUI
import RipeCore

/// The popover under the menu bar icon, in one column: the phase, the dial,
/// the transport, the length, and the soundscape.
@MainActor
struct PanelView: View {
  @ObservedObject var store: RipeStore
  @ObservedObject var ui: PanelState
  let actions: PanelActions

  static let width: CGFloat = 328
  static let inset: CGFloat = 16
  static var content: CGFloat { width - inset * 2 }

  var body: some View {
    VStack(spacing: 0) {
      header
      Dial(store: store)
        .padding(.top, 18)
      Transport(store: store)
        .padding(.top, 14)
      LengthControls(store: store, ui: ui)
        .padding(.top, 16)
      Rectangle()
        .fill(Theme.fg.opacity(0.08))
        .frame(height: 1)
        .padding(.vertical, 16)
      Soundscape(store: store, ui: ui)
    }
    .padding(PanelView.inset)
    .frame(width: PanelView.width)
    .coordinateSpace(name: panelSpace)
  }

  private var header: some View {
    HStack(spacing: 10) {
      PhaseTabs(store: store, width: PanelView.content - 38)
      Menu {
        Button(L.t("menu.settings")) { actions.settings() }
        Button(L.t("menu.about")) { actions.about() }
        Divider()
        Button(L.t("action.quit")) { actions.quit() }
      } label: {
        Image(systemName: "ellipsis.circle")
          .font(.system(size: 16, weight: .regular))
          .foregroundColor(Theme.dim)
      }
      .menuStyle(.borderlessButton)
      .menuIndicator(.hidden)
      .frame(width: 28, height: 28)
    }
  }
}

/// Focus or break: two halves with a thumb that slides between them.
@MainActor
struct PhaseTabs: View {
  @ObservedObject var store: RipeStore
  let width: CGFloat

  private let inset: CGFloat = 2
  private let height: CGFloat = 28
  private var half: CGFloat { (width - inset * 2) / 2 }

  var body: some View {
    ZStack(alignment: .leading) {
      Capsule()
        .fill(Theme.fg.opacity(0.07))
      Capsule()
        .fill(Theme.fg.opacity(0.13))
        .shadow(color: Color.black.opacity(0.12), radius: 2, x: 0, y: 1)
        .frame(width: half, height: height - inset * 2)
        .offset(x: inset + (store.phase == .rest ? half : 0))
        .animation(Theme.reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.82), value: store.phase)
      HStack(spacing: 0) {
        ForEach(Phase.allCases, id: \.self) { phase in
          let current = store.phase == phase
          Text(L.t("phase." + phase.rawValue))
            .font(Theme.font(12, current ? .semibold : .regular))
            .foregroundColor(current ? Theme.fg : Theme.dim)
            .frame(width: half, height: height - inset * 2)
            .contentShape(Rectangle())
            // The phase already chosen is left alone: only Start over resets.
            .onTapGesture { if phase != store.phase { store.selectPhase(phase) } }
        }
      }
      .padding(.horizontal, inset)
    }
    .frame(width: width, height: height)
  }
}

// ----------------------------------------------------------------- dial

/// The dial: a ring that empties clockwise as the session runs, with the
/// time in the middle. Clicking it starts or pauses.
@MainActor
struct Dial: View {
  @ObservedObject var store: RipeStore

  /// How long the wind-up at the start of a session takes.
  static let windLength = 0.8
  /// How long the ring of light at the end of a phase takes.
  static let rippleLength = 0.7

  private let size: CGFloat = 184

  /// The wind-up or the ripple is playing: frames at the display's own rate.
  private var animating: Bool {
    let now = Date()
    if let started = store.startedAt, now.timeIntervalSince(started) < Dial.windLength + 0.1 { return true }
    if let finished = store.finishedAt, now.timeIntervalSince(finished) < Dial.rippleLength + 0.1 { return true }
    return false
  }

  var body: some View {
    let animating = self.animating
    // A running clock moves slowly and needs few frames; the wind-up and
    // the ripple get every frame the display can show.
    let schedule: AnimationTimelineSchedule = .animation(
      minimumInterval: animating ? nil : 1.0 / 30.0,
      paused: !animating && !store.running)
    return Button {
      store.toggle()
    } label: {
      TimelineView(schedule) { context in
        face(at: context.date)
      }
      .frame(width: size, height: size)
      .contentShape(Circle())
    }
    .buttonStyle(PressStyle(scale: 0.985))
  }

  private func face(at date: Date) -> some View {
    let t = date.timeIntervalSince1970 * 1000
    let reduce = Theme.reduceMotion
    let remaining = 1 - store.progress(at: t)

    // Starting a session winds the dial up like a kitchen timer: the ring
    // sweeps round to full, then the clock takes over.
    let sinceStart = store.startedAt.map { date.timeIntervalSince($0) } ?? -1
    let winding = !reduce && store.running && sinceStart >= 0 && sinceStart < Dial.windLength
    let wind = winding ? Ease.inOutCubic(sinceStart / Dial.windLength) : 1

    // A phase ran out with the panel open: one ring of light leaves the dial.
    let sinceEnd = store.finishedAt.map { date.timeIntervalSince($0) } ?? -1
    let rippling = !reduce && sinceEnd >= 0 && sinceEnd < Dial.rippleLength

    let drawing = DialDrawing(
      size: size,
      fraction: winding ? wind : remaining,
      ripple: rippling ? Ease.outCubic(sinceEnd / Dial.rippleLength) : nil,
      idle: store.idle,
      paused: store.paused,
      colors: Theme.gradient(store.phase),
      track: Theme.fg.opacity(0.08)
    )
    return ZStack {
      Canvas { context, _ in drawing.draw(in: &context) }
      center(at: t)
    }
    .frame(width: size, height: size)
  }

  private func center(at t: Double) -> some View {
    let clock = Model.clock(store.remainingMs(at: t))
    let progress = store.progress(at: t)
    let color = Theme.phase(store.phase)
    return VStack(spacing: 1) {
      // The tomato ripens with the session: it fills from the bottom and
      // its colour deepens from pale to full.
      TomatoView(level: store.idle ? 1 : progress,
                 color: store.idle ? Theme.dim : color.opacity(0.4 + 0.6 * progress))
        .frame(width: 18, height: 18)
        .opacity(store.paused ? 0.55 : 1)
      Text(stateLabel)
        .font(Theme.font(12, .medium))
        .foregroundColor(store.running ? color : Theme.dim)
        .padding(.top, 5)
      ClockText(text: clock, size: clock.count > 5 ? 34 : 44)
        .opacity(store.paused ? 0.55 : 1)
      Text(detailLabel)
        .font(Theme.font(11))
        .foregroundColor(Theme.faint)
    }
  }

  private var stateLabel: String {
    if store.paused { return L.t("state.paused") }
    if store.running { return L.t("state." + store.phase.rawValue) }
    return L.t("state.ready")
  }

  private var detailLabel: String {
    store.running
      ? L.t("ends", L.time(store.timer.endsAt))
      : L.t("length", L.number(store.sessionMinutes))
  }
}

/// The ring round the dial's clock, drawn in one pass on a canvas so a
/// frame costs little and every frame of the wind-up can be shown.
struct DialDrawing {
  let size: CGFloat
  /// How much of the ring is lit, 0 to 1.
  let fraction: Double
  /// How far the ring of light has spread, 0 to 1, or nil.
  let ripple: Double?
  let idle: Bool
  let paused: Bool
  let colors: [Color]
  let track: Color

  private let stroke: CGFloat = 9
  private var orbit: CGFloat { (size - stroke) / 2 - 8 }
  private var center: CGPoint { CGPoint(x: size / 2, y: size / 2) }

  /// A point on a circle round the centre, `angle` radians clockwise from
  /// the top.
  private func point(_ angle: Double, _ radius: CGFloat) -> CGPoint {
    CGPoint(x: center.x + radius * CGFloat(sin(angle)), y: center.y - radius * CGFloat(cos(angle)))
  }

  private func dot(_ at: CGPoint, _ diameter: CGFloat) -> Path {
    Path(ellipseIn: CGRect(x: at.x - diameter / 2, y: at.y - diameter / 2, width: diameter, height: diameter))
  }

  func draw(in context: inout GraphicsContext) {
    let shown = max(0, min(1, fraction))
    let head = 2 * Double.pi * (1 - shown)
    let tint = colors.last ?? Color.red

    if let ripple = ripple {
      let radius = orbit + 14 * CGFloat(ripple)
      context.stroke(dot(center, radius * 2), with: .color(tint.opacity(0.6 * (1 - ripple))),
                     lineWidth: 2 + 2 * CGFloat(1 - ripple))
    }

    context.stroke(dot(center, orbit * 2), with: .color(track), lineWidth: stroke)
    guard shown > 0.001 else { return }

    // The ring, from its head round to the top.
    var arc = Path()
    let steps = max(2, Int(shown * 360))
    for step in 0...steps {
      let angle = head + (2 * Double.pi - head) * Double(step) / Double(steps)
      if step == 0 { arc.move(to: point(angle, orbit)) } else { arc.addLine(to: point(angle, orbit)) }
    }
    let shading = GraphicsContext.Shading.linearGradient(
      Gradient(colors: colors), startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: size, y: size))
    let style = StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round)

    // A soft glow under the ring, as if it were lit.
    var glow = context
    glow.addFilter(.blur(radius: 6))
    glow.opacity = paused ? 0.1 : (idle ? 0.22 : 0.4)
    glow.stroke(arc, with: shading, style: style)

    var ring = context
    ring.opacity = paused ? 0.45 : 1
    ring.stroke(arc, with: shading, style: style)

    // A bright bead rides at the head of the ring.
    if !idle {
      context.fill(dot(point(head, orbit), stroke * 0.44), with: .color(Color.white.opacity(paused ? 0.6 : 0.95)))
    }
  }
}

// ------------------------------------------------------------ transport

/// Start over, start or pause, skip: the three things to do to a session.
@MainActor
struct Transport: View {
  @ObservedObject var store: RipeStore

  var body: some View {
    HStack(spacing: 22) {
      RoundButton(symbol: "arrow.counterclockwise", help: L.t("action.reset")) {
        store.reset()
      }
      .opacity(store.idle ? 0.4 : 1)
      RoundButton(symbol: store.running ? "pause.fill" : "play.fill", help: toggleTitle, size: 56,
                  tint: Theme.phase(store.phase), filled: true) {
        store.toggle()
      }
      RoundButton(symbol: "forward.end.fill", help: L.t("action.skip." + store.phase.rawValue)) {
        store.skip()
      }
    }
  }

  private var toggleTitle: String {
    L.t(store.running ? "action.pause" : store.paused ? "action.resume" : "action.start")
  }
}

// --------------------------------------------------------------- length

@MainActor
struct LengthControls: View {
  @ObservedObject var store: RipeStore
  @ObservedObject var ui: PanelState

  var body: some View {
    VStack(spacing: 10) {
      MinutesStepper(store: store, ui: ui)
      HStack(spacing: 6) {
        ForEach(Model.presets[store.phase] ?? [], id: \.self) { minutes in
          Chip(title: L.number(minutes), current: store.sessionMinutes == minutes,
               tint: Theme.phase(store.phase), minWidth: 44) {
            store.setLength(minutes)
          }
        }
      }
    }
  }
}

/// The length of the session: minus and plus around a number that can be
/// typed into or scrolled over. At rest it sets the saved length; during a
/// session it moves that session only.
@MainActor
struct MinutesStepper: View {
  @ObservedObject var store: RipeStore
  @ObservedObject var ui: PanelState
  private let textState = State(initialValue: "")
  private var text: String {
    get { textState.wrappedValue }
    nonmutating set { textState.wrappedValue = newValue }
  }
  @FocusState private var focused: Bool

  private var range: ClosedRange<Int> { Model.limits[store.phase] ?? 1...180 }
  private var value: Int { store.sessionMinutes }

  var body: some View {
    HStack(spacing: 2) {
      step("minus", -1)
        .opacity(value > range.lowerBound ? 1 : 0.35)
      field
      Text(L.t("unit.min"))
        .font(Theme.font(12))
        .foregroundColor(Theme.dim)
        .padding(.trailing, 6)
      step("plus", 1)
        .opacity(value < range.upperBound ? 1 : 0.35)
    }
    .padding(2)
    .background(Capsule().fill(Theme.fg.opacity(0.06)))
    .overlay(Capsule().strokeBorder(focused ? Theme.phase(store.phase).opacity(0.8) : Color.clear, lineWidth: 1.5))
  }

  private func step(_ symbol: String, _ delta: Int) -> some View {
    Button {
      bump(delta)
    } label: {
      Image(systemName: symbol)
        .font(.system(size: 11, weight: .bold))
        .foregroundColor(Theme.fg)
        .frame(width: 26, height: 26)
        .background(Circle().fill(Theme.fg.opacity(0.08)))
        .contentShape(Circle())
    }
    .buttonStyle(PressStyle(scale: 0.9))
  }

  private var field: some View {
    let box = TextField("", text: textState.projectedValue)
      .textFieldStyle(.plain)
      .font(Theme.font(13, .semibold).monospacedDigit())
      .multilineTextAlignment(.trailing)
      .frame(width: 34, height: 26)
      .padding(.leading, 8)
      .focused($focused)
    let typed = box
      .onSubmit { submit() }
      .onExitCommand { cancel() }
      .onChange(of: text) { digitsOnly($0) }
      .onChange(of: focused) { focusChanged($0) }
    return typed
      .onChange(of: value) { valueChanged($0) }
      .onChange(of: ui.editRequest) { editRequested($0) }
      .onAppear { show() }
      .background(RegionReporter(id: "stepper", ui: ui))
  }

  private func submit() {
    commit()
    focused = false
  }

  private func cancel() {
    text = String(value)
    focused = false
  }

  private func digitsOnly(_ typed: String) {
    let digits = String(typed.filter(\.isNumber).prefix(3))
    if digits != typed { text = digits }
  }

  private func focusChanged(_ now: Bool) {
    if !now { commit() }
  }

  private func valueChanged(_ next: Int) {
    if !focused { text = String(next) }
  }

  private func editRequested(_ request: Int) {
    focused = true
  }

  private func show() {
    text = String(value)
  }

  private func bump(_ delta: Int) {
    let next = max(range.lowerBound, min(range.upperBound, value + delta))
    if next != value { store.setLength(next) }
  }

  private func commit() {
    if let typed = Int(text) {
      let next = max(range.lowerBound, min(range.upperBound, typed))
      if next != value { store.setLength(next) }
    }
    text = String(store.sessionMinutes)
  }
}

// ----------------------------------------------------------- soundscape

/// The mixer: a volume, fourteen sounds to layer, and the mixes saved from
/// them.
@MainActor
struct Soundscape: View {
  @ObservedObject var store: RipeStore
  @ObservedObject var ui: PanelState
  private let nameState = State(initialValue: "")
  private var name: String {
    get { nameState.wrappedValue }
    nonmutating set { nameState.wrappedValue = newValue }
  }
  @FocusState private var naming: Bool

  private let spacing: CGFloat = 8
  private var tileWidth: CGFloat { (PanelView.content - spacing * 3) / 4 }

  private var canSave: Bool {
    !store.settings.active.isEmpty && store.currentMix == nil && store.settings.mixes.count < Model.maxMixes
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 8) {
        Text(L.t("sounds.title"))
          .font(Theme.font(13, .semibold))
          .foregroundColor(Theme.fg)
        Spacer(minLength: 8)
        if store.soundsAvailable { volume }
      }
      .frame(height: 26)
      if store.soundsAvailable {
        tiles
        if !store.settings.mixes.isEmpty || canSave || ui.namingMix {
          mixes
        }
      }
      if let note = note {
        Text(note)
          .font(Theme.font(11))
          .foregroundColor(Theme.faint)
          .lineSpacing(2)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  /// Said only when something is wrong; how to use the tiles is in their
  /// tooltip.
  private var note: String? {
    if !store.soundsAvailable { return L.t("sounds.missing") }
    if let failed = store.soundError { return L.t("sounds.error", L.t("sound." + failed)) }
    return nil
  }

  private var volume: some View {
    HStack(spacing: 6) {
      Image(systemName: "speaker.fill")
        .font(.system(size: 10))
        .foregroundColor(Theme.faint)
      Slider(value: Binding(get: { store.settings.master }, set: { store.setMaster($0) }), in: 0...1)
        .controlSize(.small)
        .tint(Theme.accent)
        .frame(width: 104)
        .background(RegionReporter(id: "master", ui: ui))
      Image(systemName: "speaker.wave.3.fill")
        .font(.system(size: 10))
        .foregroundColor(Theme.faint)
      RoundButton(symbol: store.audible ? "stop.fill" : "play.fill",
                  help: L.t(store.audible ? "sounds.stop" : "sounds.play"),
                  size: 26, tint: Theme.accent, filled: store.audible) {
        store.toggleAmbient()
      }
      .padding(.leading, 4)
    }
  }

  private var tiles: some View {
    let breathing = store.audible && !Theme.reduceMotion
    let rows = stride(from: 0, to: Model.sounds.count, by: 4).map { Array(Model.sounds[$0..<min($0 + 4, Model.sounds.count)]) }
    return TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !breathing)) { context in
      VStack(alignment: .leading, spacing: spacing) {
        ForEach(0..<rows.count, id: \.self) { row in
          HStack(spacing: spacing) {
            ForEach(rows[row], id: \.self) { id in
              tile(id, date: context.date, breathing: breathing)
            }
          }
        }
      }
    }
  }

  private func tile(_ id: String, date: Date, breathing: Bool) -> some View {
    let index = Model.sounds.firstIndex(of: id) ?? 0
    // Each tile breathes at its own pace, so the mixer never pulses as a block.
    let tempo = Double(3200 + (index * 470) % 1900) / 1000
    let breath = breathing ? (1 - cos(2 * Double.pi * date.timeIntervalSinceReferenceDate / tempo)) / 2 : 0
    let active = store.soundActive(id)
    return SoundTile(
      label: L.t("sound." + id),
      symbol: soundSymbol(id),
      active: active,
      sounding: active && store.audible,
      level: store.settings.level(id),
      breath: breath,
      width: tileWidth,
      hint: L.t("sounds.hint"),
      onToggle: { store.toggleSound(id) },
      onLevel: { store.setSoundLevel(id, $0) }
    )
    .background(RegionReporter(id: "tile:" + id, ui: ui))
  }

  /// Saved mixes, and a way to save the one that is picked now.
  private var mixes: some View {
    FlowLayout(spacing: 6) {
      ForEach(Array(store.settings.mixes.enumerated()), id: \.element.name) { index, mix in
        Chip(title: mix.name, current: index == store.currentMix) {
          store.loadMix(mix.name)
        }
        .contextMenu {
          Button(L.t("mix.remove")) { store.deleteMix(mix.name) }
        }
      }
      if canSave && !ui.namingMix {
        Chip(title: L.t("mix.save"), current: false) {
          name = ""
          ui.namingMix = true
        }
      }
      if ui.namingMix {
        TextField(L.t("mix.name"), text: nameState.projectedValue)
          .textFieldStyle(.plain)
          .font(Theme.font(12))
          .padding(.horizontal, 10)
          .frame(width: 170, height: 24)
          .background(Capsule().fill(Theme.fg.opacity(0.07)))
          .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.8), lineWidth: 1.5))
          .focused($naming)
          .onSubmit {
            store.saveMix(name)
            ui.namingMix = false
          }
          .onExitCommand { ui.namingMix = false }
          .onChange(of: naming) { now in
            if !now { ui.namingMix = false }
          }
          .onChange(of: name) { typed in
            if typed.count > Model.maxMixName { name = String(typed.prefix(Model.maxMixName)) }
          }
          .task {
            // Once the field is in the window, it takes the keyboard.
            await MainActor.run { naming = true }
          }
      }
    }
  }
}
