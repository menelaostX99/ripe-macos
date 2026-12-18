import AppKit
import SwiftUI
import RipeCore

extension Date {
  /// Milliseconds since 1970, the unit the timer and its state file use.
  static var ms: Double { Date().timeIntervalSince1970 * 1000 }
}

enum Paths {
  static let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("Ripe", isDirectory: true)
  static let settings = support.appendingPathComponent("settings.json")
  static let state = support.appendingPathComponent("state.json")
  static let resources = Bundle.main.resourceURL ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
  static let sounds = resources.appendingPathComponent("Sounds", isDirectory: true)
}

/// The translation catalogs (Resources/i18n), in the first of the user's
/// languages Ripe has.
final class Localizer {
  let catalog: Catalog
  private let numbers = NumberFormatter()
  private let times = DateFormatter()

  init() {
    catalog = Catalog(
      shared: Paths.resources.appendingPathComponent("i18n"),
      preferred: Locale.preferredLanguages
    )
    numbers.numberStyle = .decimal
    numbers.maximumFractionDigits = 0
    times.dateStyle = .none
    times.timeStyle = .short
  }

  func t(_ key: String, _ args: String...) -> String {
    Catalog.fill(catalog.t(key), args)
  }

  func tn(_ key: String, _ n: Int, _ args: String...) -> String {
    Catalog.fill(catalog.tn(key, n), args)
  }

  func number(_ n: Int) -> String {
    numbers.string(from: NSNumber(value: n)) ?? String(n)
  }

  /// A clock time, "14:05" or "2:05 PM" as the user's region has it.
  func time(_ ms: Double) -> String {
    times.string(from: Date(timeIntervalSince1970: ms / 1000))
  }
}

let L = Localizer()

/// The coordinate space the panel reports its scrollable regions in.
let panelSpace = "ripe.panel"

enum Theme {
  /// Ripe's own red: the accent the tomato wears.
  static let accentColor = NSColor(srgbRed: 0.878, green: 0.337, blue: 0.294, alpha: 1)
  static let accent = Color(nsColor: accentColor)
  static let onAccent = Color.white
  static let fg = Color(nsColor: .labelColor)
  static let dim = Color(nsColor: .secondaryLabelColor)
  static let faint = Color(nsColor: .tertiaryLabelColor)
  static let shade = Color(nsColor: .windowBackgroundColor)
  static let corner: CGFloat = 8

  /// A break wears the green of the tomato's leaves.
  static let leaf = Color(nsColor: NSColor(srgbRed: 0.27, green: 0.66, blue: 0.43, alpha: 1))

  /// Focus is tomato red; a break is leaf green.
  static func phase(_ phase: Phase) -> Color {
    phase == .focus ? accent : leaf
  }

  /// The ring's colours, from where the light falls to where it does not.
  static func gradient(_ phase: Phase) -> [Color] {
    phase == .focus
      ? [Color(nsColor: NSColor(srgbRed: 1.0, green: 0.52, blue: 0.36, alpha: 1)),
         Color(nsColor: NSColor(srgbRed: 0.86, green: 0.25, blue: 0.27, alpha: 1))]
      : [Color(nsColor: NSColor(srgbRed: 0.47, green: 0.82, blue: 0.52, alpha: 1)),
         Color(nsColor: NSColor(srgbRed: 0.16, green: 0.58, blue: 0.42, alpha: 1))]
  }

  static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

  static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
    .system(size: size, weight: weight)
  }
}

enum Ease {
  static func outCubic(_ t: Double) -> Double {
    let x = max(0, min(1, t))
    return 1 - pow(1 - x, 3)
  }

  /// Starts gently, ends gently: no lurch on the first frame.
  static func inOutCubic(_ t: Double) -> Double {
    let x = max(0, min(1, t))
    return x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
  }
}

// ---- the tomato

/// Ripe's mark, drawn on a 16-unit grid (the same paths as tomato.svg).
enum TomatoPath {
  private static func grid(_ rect: CGRect) -> (CGFloat, CGFloat, CGFloat) {
    let unit = min(rect.width, rect.height) / 16
    return (unit, rect.midX - 8 * unit, rect.midY - 8 * unit)
  }

  static func body(in rect: CGRect) -> CGPath {
    let (u, x0, y0) = grid(rect)
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x0 + x * u, y: y0 + y * u) }
    let path = CGMutablePath()
    path.move(to: p(8, 5.6))
    path.addCurve(to: p(14.4, 10.1), control1: p(11.9, 5.6), control2: p(14.4, 7.4))
    path.addCurve(to: p(8, 15), control1: p(14.4, 13), control2: p(11.7, 15))
    path.addCurve(to: p(1.6, 10.1), control1: p(4.3, 15), control2: p(1.6, 13))
    path.addCurve(to: p(8, 5.6), control1: p(1.6, 7.4), control2: p(4.1, 5.6))
    path.closeSubpath()
    return path
  }

  static func stem(in rect: CGRect) -> CGPath {
    let (u, x0, y0) = grid(rect)
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x0 + x * u, y: y0 + y * u) }
    let path = CGMutablePath()
    path.move(to: p(8, 6.4))
    path.addCurve(to: p(4.3, 3.4), control1: p(7.4, 5), control2: p(6, 4.2))
    path.move(to: p(8, 6.4))
    path.addCurve(to: p(8.9, 1.4), control1: p(8, 4.6), control2: p(8.2, 3))
    path.move(to: p(8, 6.4))
    path.addCurve(to: p(11.7, 3.4), control1: p(8.7, 5), control2: p(10, 4.2))
    return path
  }

  /// The top of the filling: the body fills from the bottom up to `level`.
  static func waterline(in rect: CGRect, level: Double) -> CGFloat {
    let (u, _, y0) = grid(rect)
    let empty = CGFloat(max(0, min(1, 1 - level)))
    return y0 + (5.6 + 9.4 * empty) * u
  }

  /// The menu bar icon: a template image, so it follows the menu bar's colour.
  static func menuBarImage(level: Double) -> NSImage {
    let image = NSImage(size: NSSize(width: 16, height: 16), flipped: true) { rect in
      guard let cg = NSGraphicsContext.current?.cgContext else { return false }
      let u = min(rect.width, rect.height) / 16
      cg.setStrokeColor(NSColor.black.cgColor)
      cg.setFillColor(NSColor.black.cgColor)

      let water = TomatoPath.waterline(in: rect, level: level)
      cg.saveGState()
      cg.clip(to: CGRect(x: rect.minX, y: water, width: rect.width, height: rect.maxY - water))
      cg.addPath(TomatoPath.body(in: rect))
      cg.fillPath()
      cg.restoreGState()

      cg.setLineJoin(.round)
      cg.setLineWidth(1.3 * u)
      cg.addPath(TomatoPath.body(in: rect))
      cg.strokePath()

      cg.setLineCap(.round)
      cg.setLineWidth(1.7 * u)
      cg.addPath(TomatoPath.stem(in: rect))
      cg.strokePath()
      return true
    }
    image.isTemplate = true
    return image
  }
}

@MainActor
struct TomatoView: View {
  var level: Double = 1
  var color: Color

  var body: some View {
    let level = self.level
    let color = self.color
    return Canvas { context, size in
      let rect = CGRect(origin: .zero, size: size)
      let u = min(size.width, size.height) / 16
      let body = Path(TomatoPath.body(in: rect))
      let water = TomatoPath.waterline(in: rect, level: level)
      var filling = context
      filling.clip(to: Path(CGRect(x: 0, y: water, width: size.width, height: max(0, size.height - water))))
      filling.fill(body, with: .color(color))
      context.stroke(body, with: .color(color), style: StrokeStyle(lineWidth: 1.3 * u, lineJoin: .round))
      context.stroke(Path(TomatoPath.stem(in: rect)), with: .color(color), style: StrokeStyle(lineWidth: 1.7 * u, lineCap: .round))
    }
  }
}

/// A ring that empties clockwise from the top, like a clock hand sweeping,
/// as `remaining` falls from 1 to 0, over a faint full track.
@MainActor
struct RingView: View {
  var remaining: Double
  var color: Color
  var track: Color
  var lineWidth: CGFloat

  var body: some View {
    let fraction = max(0, min(1, remaining))
    ZStack {
      Circle().stroke(track, lineWidth: lineWidth)
      Circle()
        .trim(from: 1 - fraction, to: 1)
        .stroke(fraction > 0.001 ? color : Color.clear, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        .rotationEffect(.degrees(-90))
    }
    .padding(lineWidth / 2)
  }
}
