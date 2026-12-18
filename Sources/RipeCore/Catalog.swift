import Foundation

/// The translation catalogs in i18n/, read the way the plugin reads them:
/// a key the chosen language leaves out falls back to English, and a plural
/// entry is an object of CLDR forms ("one", "few", "many", "other").
///
/// `overrides` holds catalogs whose keys win over the shared ones in every
/// language: text that has to say something different on a Mac.
public final class Catalog {
  public let language: String
  private let table: [String: Any]

  public init(shared: URL, overrides: URL? = nil, preferred: [String]) {
    let chosen = Catalog.match(preferred, available: Catalog.languages(in: shared))
    var table: [String: Any] = [:]

    func merge(_ directory: URL?, _ code: String) {
      guard let directory = directory,
            let data = try? Data(contentsOf: directory.appendingPathComponent(code + ".json")),
            let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
      else { return }
      table.merge(object) { _, new in new }
    }

    merge(shared, "en")
    if chosen != "en" { merge(shared, chosen) }
    merge(overrides, "en")
    if chosen != "en" { merge(overrides, chosen) }

    self.language = chosen
    self.table = table
  }

  /// The language codes that have a catalog in `directory`.
  public static func languages(in directory: URL) -> Set<String> {
    let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
    return Set(files.filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) })
  }

  /// The first of the user's languages that has a catalog, else English.
  public static func match(_ preferred: [String], available: Set<String>) -> String {
    for raw in preferred {
      let tag = raw.replacingOccurrences(of: "_", with: "-").lowercased()
      if let exact = available.first(where: { $0.lowercased() == tag }) { return exact }
      let parts = tag.split(separator: "-").map(String.init)
      guard let base = parts.first else { continue }
      if base == "zh" {
        // Only Simplified Chinese has a catalog.
        let simplified = parts.count == 1 || parts.contains("hans") || parts.contains("cn") || parts.contains("sg")
        if simplified, available.contains("zh-CN") { return "zh-CN" }
        continue
      }
      if let match = available.first(where: { $0.lowercased() == base }) { return match }
    }
    return "en"
  }

  /// The CLDR plural form of `n` in `language`, for the languages Ripe has.
  public static func plural(_ n: Int, language: String) -> String {
    let base = language.split(separator: "-").first.map(String.init) ?? language
    switch base {
    case "ja", "zh":
      return "other"
    case "fr", "pt":
      return n == 0 || n == 1 ? "one" : "other"
    case "pl":
      if n == 1 { return "one" }
      let ones = n % 10, tens = n % 100
      return (2...4).contains(ones) && !(12...14).contains(tens) ? "few" : "many"
    default:
      return n == 1 ? "one" : "other"
    }
  }

  public func t(_ key: String) -> String {
    if let text = table[key] as? String { return text }
    if let forms = table[key] as? [String: Any], let other = forms["other"] as? String { return other }
    return key
  }

  public func tn(_ key: String, _ n: Int) -> String {
    guard let forms = table[key] as? [String: Any] else { return t(key) }
    let form = Catalog.plural(n, language: language)
    return forms[form] as? String ?? forms["other"] as? String ?? key
  }

  /// Qt's `arg`: puts the arguments in place of %1, %2, … in one pass, so
  /// an argument that itself holds "%2" is left alone.
  public static func fill(_ template: String, _ args: [String]) -> String {
    var out = ""
    let chars = Array(template)
    var i = 0
    while i < chars.count {
      if chars[i] == "%", i + 1 < chars.count, let digit = chars[i + 1].wholeNumberValue,
         digit >= 1, digit <= args.count {
        out += args[digit - 1]
        i += 2
      } else {
        out.append(chars[i])
        i += 1
      }
    }
    return out
  }
}
