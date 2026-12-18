import AppKit
import SwiftUI
import RipeCore

/// What the panel is doing besides showing the timer, shared with the key
/// handler.
@MainActor
final class PanelState: ObservableObject {
  /// Typing a name for the mix that is playing.
  @Published var namingMix = false
  /// Bumped by the E key: the minutes field takes the keyboard.
  @Published var editRequest = 0
  /// Where the controls that answer to the scroll wheel sit, in `panelSpace`.
  var regions: [String: CGRect] = [:]

  func editMinutes() { editRequest += 1 }

  func reset() {
    namingMix = false
  }

  func region(at point: CGPoint) -> String? {
    regions.first { $0.value.contains(point) }?.key
  }
}

/// What the panel's menu can ask of the app.
struct PanelActions {
  let settings: () -> Void
  let about: () -> Void
  let quit: () -> Void
}

/// Tells the panel where a control sits, so a scroll over it can reach it.
@MainActor
struct RegionReporter: View {
  let id: String
  let ui: PanelState

  var body: some View {
    GeometryReader { geometry in
      let frame = geometry.frame(in: .named(panelSpace))
      Color.clear
        .onAppear { ui.regions[id] = frame }
        .onChange(of: frame) { ui.regions[id] = $0 }
    }
  }
}

/// A button that gives a little under the pointer.
struct PressStyle: ButtonStyle {
  var scale: CGFloat = 0.97

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed ? scale : 1)
      .brightness(configuration.isPressed ? -0.05 : 0)
      .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
  }
}

/// A round button that is only a symbol. Quiet by default; `filled` makes
/// it the one loud thing in the panel.
@MainActor
struct RoundButton: View {
  let symbol: String
  var help: String = ""
  var size: CGFloat = 40
  var tint: Color = Theme.fg
  var filled = false
  let action: () -> Void

  // A plain State, not the @State macro: the macro's plugin comes only
  // with the full Xcode, and Ripe builds with the Command Line Tools.
  private let hoveringState = State(initialValue: false)
  private var hovering: Bool {
    get { hoveringState.wrappedValue }
    nonmutating set { hoveringState.wrappedValue = newValue }
  }

  var body: some View {
    let plate: Color = filled ? tint : Theme.fg.opacity(hovering ? 0.13 : 0.07)
    let glow: Color = filled ? tint.opacity(0.35) : Color.clear
    return Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: size * 0.36, weight: .semibold))
        .foregroundColor(filled ? Color.white : tint)
        .frame(width: size, height: size)
        .background(Circle().fill(plate))
        .brightness(filled && hovering ? 0.06 : 0)
        .shadow(color: glow, radius: 8, x: 0, y: 3)
        .contentShape(Circle())
    }
    .buttonStyle(PressStyle(scale: 0.94))
    .help(help)
    .onHover { hovering = $0 }
  }
}

/// The clock's digits: as wide as each other, so the clock does not shuffle
/// sideways, and on macOS 14 a digit that changes rolls over.
@MainActor
struct ClockText: View {
  let text: String
  let size: CGFloat

  var body: some View {
    let label = Text(text)
      .font(.system(size: size, weight: .light, design: .rounded).monospacedDigit())
      .foregroundColor(Theme.fg)
    if #available(macOS 14.0, *) {
      if Theme.reduceMotion {
        label
      } else {
        label
          .contentTransition(.numericText(countsDown: true))
          .animation(.easeOut(duration: 0.3), value: text)
      }
    } else {
      label
    }
  }
}

/// One sound in the mix. A click adds or removes it; dragging across the
/// tile (or scrolling over it) sets how loud it is, shown by the bar along
/// its foot. While its sound plays, the bar slowly breathes.
@MainActor
struct SoundTile: View {
  let label: String
  let symbol: String
  let active: Bool
  /// Playing right now, as opposed to merely picked for the next session.
  let sounding: Bool
  let level: Double
  /// 0 to 1 and back while the sound plays: a sign of life, not a meter.
  let breath: Double
  let width: CGFloat
  let hint: String
  let onToggle: () -> Void
  let onLevel: (Double) -> Void

  private let hoveringState = State(initialValue: false)
  private var hovering: Bool {
    get { hoveringState.wrappedValue }
    nonmutating set { hoveringState.wrappedValue = newValue }
  }
  private let pressedState = State(initialValue: false)
  private var pressed: Bool {
    get { pressedState.wrappedValue }
    nonmutating set { pressedState.wrappedValue = newValue }
  }
  private let draggingState = State(initialValue: false)
  private var dragging: Bool {
    get { draggingState.wrappedValue }
    nonmutating set { draggingState.wrappedValue = newValue }
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
    let plate: Color = active
      ? Theme.accent.opacity(pressed ? 0.26 : hovering ? 0.2 : 0.14)
      : Theme.fg.opacity(pressed ? 0.14 : hovering ? 0.1 : 0.055)
    let barWidth = max(0, width - 22)
    let filled = barWidth * CGFloat(max(0, min(1, level)))
    return VStack(spacing: 3) {
      Image(systemName: symbol)
        .font(.system(size: 14, weight: .medium))
        .frame(height: 17)
        .foregroundColor(active ? Theme.accent : Theme.dim)
      Text(label)
        .font(Theme.font(10, active ? .medium : .regular))
        .lineLimit(1)
        .truncationMode(.tail)
        .foregroundColor(active ? Theme.fg : Theme.dim)
      ZStack(alignment: .leading) {
        Capsule().fill(Theme.accent.opacity(0.2))
        Capsule()
          .fill(Theme.accent.opacity(sounding ? 0.7 + 0.3 * breath : 0.55))
          .frame(width: filled)
      }
      .frame(width: barWidth, height: 3)
      .opacity(active ? 1 : 0)
    }
    .padding(.horizontal, 4)
    .frame(width: width, height: 50)
    .background(shape.fill(plate))
    .contentShape(Rectangle())
    .onHover { hovering = $0 }
    .gesture(
      DragGesture(minimumDistance: 0)
        .onChanged { value in
          pressed = true
          if !dragging && abs(value.translation.width) > 5 { dragging = true }
          if dragging { onLevel(max(0.05, min(1, Double(value.location.x / width)))) }
        }
        .onEnded { _ in
          if !dragging { onToggle() }
          dragging = false
          pressed = false
        }
    )
    .help(hint)
  }
}

/// A saved mix, or a length to pick: a small capsule to click. A name is
/// the user's own text, so it is only ever drawn as plain text.
@MainActor
struct Chip: View {
  let title: String
  let current: Bool
  var tint: Color = Theme.accent
  var minWidth: CGFloat = 0
  let action: () -> Void

  private let hoveringState = State(initialValue: false)
  private var hovering: Bool {
    get { hoveringState.wrappedValue }
    nonmutating set { hoveringState.wrappedValue = newValue }
  }

  var body: some View {
    let plate: Color = current ? tint.opacity(hovering ? 0.24 : 0.17) : Theme.fg.opacity(hovering ? 0.11 : 0.06)
    return Button(action: action) {
      Text(title)
        .font(Theme.font(12, current ? .semibold : .regular).monospacedDigit())
        .lineLimit(1)
        .truncationMode(.tail)
        .foregroundColor(current ? tint : Theme.dim)
        .frame(maxWidth: 140)
        .padding(.horizontal, 10)
        .frame(minWidth: minWidth)
        .frame(height: 24)
        .background(Capsule().fill(plate))
        .contentShape(Capsule())
    }
    .buttonStyle(PressStyle())
    .onHover { hovering = $0 }
  }
}

/// Lays its children out in rows, wrapping when a row is full.
struct FlowLayout: Layout {
  var spacing: CGFloat = 6

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let limit = proposal.width ?? .infinity
    var x: CGFloat = 0
    var y: CGFloat = 0
    var row: CGFloat = 0
    var widest: CGFloat = 0
    for view in subviews {
      let size = view.sizeThatFits(.unspecified)
      if x > 0 && x + size.width > limit {
        x = 0
        y += row + spacing
        row = 0
      }
      widest = max(widest, x + size.width)
      x += size.width + spacing
      row = max(row, size.height)
    }
    return CGSize(width: proposal.width ?? widest, height: y + row)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    var x = bounds.minX
    var y = bounds.minY
    var row: CGFloat = 0
    for view in subviews {
      let size = view.sizeThatFits(.unspecified)
      if x > bounds.minX && x + size.width > bounds.maxX {
        x = bounds.minX
        y += row + spacing
        row = 0
      }
      view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
      x += size.width + spacing
      row = max(row, size.height)
    }
  }
}

/// SF Symbols standing in for Blanket's icons, which are SVG.
let soundSymbols: [String: String] = [
  "rain": "cloud.rain.fill",
  "storm": "cloud.bolt.rain.fill",
  "wind": "wind",
  "waves": "water.waves",
  "stream": "drop.fill",
  "birds": "bird.fill",
  "summer-night": "moon.stars.fill",
  "fireplace": "flame.fill",
  "coffee-shop": "cup.and.saucer.fill",
  "city": "building.2.fill",
  "train": "tram.fill",
  "boat": "sailboat.fill",
  "white-noise": "waveform",
  "pink-noise": "waveform.path",
]

func soundSymbol(_ id: String) -> String {
  let name = soundSymbols[id] ?? "speaker.wave.2.fill"
  return NSImage(systemSymbolName: name, accessibilityDescription: nil) == nil ? "speaker.wave.2.fill" : name
}
