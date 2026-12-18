import XCTest
import RipeCore

final class CatalogTests: XCTestCase {
  // Tests/RipeCoreTests/CatalogTests.swift → the repository's root.
  let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

  var shared: URL { root.appendingPathComponent("i18n") }

  func testLanguageMatching() {
    let available = Catalog.languages(in: shared)
    XCTAssertTrue(available.contains("el"))
    XCTAssertEqual(Catalog.match(["el-GR", "en-GB"], available: available), "el")
    XCTAssertEqual(Catalog.match(["pt-BR"], available: available), "pt")
    XCTAssertEqual(Catalog.match(["zh-Hans-CN"], available: available), "zh-CN")
    XCTAssertEqual(Catalog.match(["zh-Hant-TW", "ja-JP"], available: available), "ja")
    XCTAssertEqual(Catalog.match(["ko-KR"], available: available), "en")
    XCTAssertEqual(Catalog.match(["en-GB", "el"], available: available), "en")
  }

  func testPlurals() {
    XCTAssertEqual(Catalog.plural(1, language: "en"), "one")
    XCTAssertEqual(Catalog.plural(0, language: "en"), "other")
    XCTAssertEqual(Catalog.plural(0, language: "fr"), "one")
    XCTAssertEqual(Catalog.plural(3, language: "pl"), "few")
    XCTAssertEqual(Catalog.plural(13, language: "pl"), "many")
    XCTAssertEqual(Catalog.plural(22, language: "pl"), "few")
    XCTAssertEqual(Catalog.plural(1, language: "ja"), "other")
  }

  func testFill() {
    XCTAssertEqual(Catalog.fill("%1%", ["60"]), "60%")
    XCTAssertEqual(Catalog.fill("%2 then %1", ["a", "%2"]), "%2 then a")
    XCTAssertEqual(Catalog.fill("100%", []), "100%")
  }

  func testCatalogs() {
    let greek = Catalog(shared: shared, preferred: ["el"])
    XCTAssertEqual(greek.language, "el")
    XCTAssertNotEqual(greek.t("phase.focus"), "Focus")
    XCTAssertTrue(greek.tn("alert.focus.done", 1).contains("%1"))
    let english = Catalog(shared: shared, preferred: ["en"])
    XCTAssertFalse(english.t("sounds.missing").contains("omarchy"))
    XCTAssertFalse(greek.t("sounds.missing").contains("omarchy"))
    XCTAssertEqual(english.t("no.such.key"), "no.such.key")
    // One minute is "1 minute", in the next-phase line too.
    XCTAssertEqual(Catalog.fill(english.tn("alert.break.body", 1), ["1"]), "Ready for 1 minute of focus?")
    XCTAssertEqual(Catalog.fill(english.tn("alert.break.body", 25), ["25"]), "Ready for 25 minutes of focus?")
    XCTAssertTrue(greek.tn("alert.break.body", 1).contains("λεπτό "))
    // A plain string answers for every number.
    XCTAssertEqual(Catalog.fill(english.tn("alert.focus.body", 1), ["1"]), "Time for a 1-minute break.")
  }
}
