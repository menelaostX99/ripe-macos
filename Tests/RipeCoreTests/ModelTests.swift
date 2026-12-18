import XCTest
import RipeCore

// The same cases as tests/model.test.js, against the Swift port.
final class ModelTests: XCTestCase {
  let MIN = 60000.0
  let t0 = 1_000_000.0

  func testSettingsSurviveARoundTrip() {
    XCTAssertEqual(Model.sanitizeSettings(["focus": 50]).focus, 50)
    let twice = Model.sanitizeSettings(Model.sanitizeSettings(["focus": 42, "break": 7]).json)
    XCTAssertEqual(twice.focus, 42)
    XCTAssertEqual(twice.rest, 7)
    XCTAssertEqual(Model.sanitizeSettings(["focus": 9999]).focus, 180)
    XCTAssertEqual(Model.sanitizeSettings(["focus": "abc"]).focus, 25)
    XCTAssertEqual(Model.sanitizeSettings(["focus": "50"]).focus, 50)
    XCTAssertEqual(Model.sanitizeSettings(nil).rest, 5)
    XCTAssertEqual(Model.sanitizeSettings(nil).overlay, true)
  }

  func testOldBreakLengthIsKept() {
    XCTAssertEqual(Model.sanitizeSettings(["short": 9, "long": 20, "rounds": 4]).rest, 9)
  }

  func testUntrustedSettingsAreCleaned() {
    let dirty = Model.sanitizeSettings([
      "active": ["rain", "<img src=x>", "rain", 7] as [Any],
      "levels": ["rain": 9, "<b>": 1, "wind": "x"] as [String: Any],
      "master": -3,
    ] as [String: Any])
    XCTAssertEqual(dirty.active, ["rain"])
    XCTAssertEqual(dirty.levels, ["rain": 1])
    XCTAssertEqual(dirty.master, 0)
    XCTAssertEqual(Model.sanitizeState(["phase": "<script>", "status": 4] as [String: Any]).phase, .focus)
    XCTAssertEqual(Model.sanitizeState(["phase": "long", "status": 4] as [String: Any]).status, .idle)
    XCTAssertEqual(Model.sanitizeState(["phase": "break"]).phase, .rest)
  }

  func testClock() {
    XCTAssertEqual(Model.clock(25 * MIN), "25:00")
    XCTAssertEqual(Model.clock(999), "00:01")
    XCTAssertEqual(Model.clock(0), "00:00")
    XCTAssertEqual(Model.clock(90 * MIN), "1:30:00")
    XCTAssertEqual(Model.clockTemplate("24:59"), "00:00")
    XCTAssertEqual(Phase.focus.other, .rest)
    XCTAssertEqual(Phase.rest.other, .focus)
  }

  func testTimer() {
    let settings = Model.sanitizeSettings(["focus": 25, "break": 5])

    // Start, pause, resume: the remaining time is carried, the plan is kept.
    var timer = Model.begin(.idle(.focus), settings, t0)
    XCTAssertEqual(timer.status, .running)
    XCTAssertEqual(timer.endsAt, t0 + 25 * MIN)
    XCTAssertEqual(timer.plannedMs, 25 * MIN)
    XCTAssertEqual(Model.begin(timer, settings, t0 + 5), timer)
    timer = Model.pause(timer, t0 + 10 * MIN)
    XCTAssertEqual(timer.status, .paused)
    XCTAssertEqual(timer.remainingMs, 15 * MIN)
    XCTAssertEqual(Model.remaining(timer, settings, t0 + 99 * MIN), 15 * MIN)
    timer = Model.begin(timer, settings, t0 + 20 * MIN)
    XCTAssertEqual(timer.endsAt, t0 + 35 * MIN)
    XCTAssertEqual(timer.plannedMs, 25 * MIN)
    XCTAssertEqual(Model.remaining(.idle(.rest), settings, t0), 5 * MIN)

    // "+5" moves this session and nothing else.
    let before = settings
    timer = Model.adjust(timer, 5 * MIN, t0 + 20 * MIN)
    XCTAssertEqual(timer.endsAt, t0 + 40 * MIN)
    XCTAssertEqual(timer.plannedMs, 30 * MIN)
    XCTAssertEqual(settings, before)
    // Taking off more than is left stops a second short of the end.
    XCTAssertEqual(Model.adjust(timer, -90 * MIN, t0 + 20 * MIN).endsAt, t0 + 20 * MIN + 1000)
    // A paused session moves too; an idle one has nothing to move.
    let held = Model.adjust(Model.pause(timer, t0 + 30 * MIN), -5 * MIN, t0 + 31 * MIN)
    XCTAssertEqual(held.remainingMs, 5 * MIN)
    XCTAssertEqual(held.plannedMs, 25 * MIN)
    XCTAssertEqual(Model.adjust(.idle(.focus), 5 * MIN, t0).status, .idle)
    // A session cannot be stretched past three hours.
    XCTAssertEqual(Model.adjust(timer, 999 * MIN, t0 + 20 * MIN).endsAt, t0 + 20 * MIN + 180 * MIN)

    // The end of a phase lines up the other one, started or not as asked.
    var done = Model.finish(timer, settings, t0 + 40 * MIN)
    XCTAssertEqual(done.finished, .focus)
    XCTAssertEqual(done.minutes, 30)
    XCTAssertEqual(done.auto, true)
    XCTAssertEqual(done.timer.phase, .rest)
    XCTAssertEqual(done.timer.status, .running)
    XCTAssertEqual(done.timer.endsAt, t0 + 45 * MIN)
    done = Model.finish(done.timer, settings, t0 + 45 * MIN)
    XCTAssertEqual(done.finished, .rest)
    XCTAssertEqual(done.auto, false)
    XCTAssertEqual(done.timer.status, .idle)
    XCTAssertEqual(done.timer.phase, .focus)

    // Jumping phase drops the session; picking the idle phase again is a no-op.
    XCTAssertEqual(Model.select(timer, .rest).status, .idle)
    let resting = RipeTimer.idle(.focus)
    XCTAssertEqual(Model.select(resting, .focus), resting)
  }

  func testRestore() {
    let saved: [String: Any] = ["phase": "focus", "status": "running", "endsAt": t0 + 50 * MIN, "plannedMs": 50 * MIN]
    var back = Model.restore(saved, t0 + 20 * MIN)
    XCTAssertNil(back.missed)
    XCTAssertEqual(back.timer.status, .running)
    back = Model.restore(saved, t0 + 90 * MIN)
    XCTAssertEqual(back.missed, Missed(phase: .focus, minutes: 50, endedAt: t0 + 50 * MIN))
    XCTAssertEqual(back.timer.phase, .rest)
    XCTAssertEqual(back.timer.status, .idle)
    XCTAssertNil(Model.restore(["phase": "break", "status": "paused", "remainingMs": 2 * MIN] as [String: Any], t0).missed)
    XCTAssertEqual(Model.restore("junk", t0).timer.status, .idle)
    XCTAssertEqual(Model.sanitizeState(["heldDnd": true, "heldAwake": "yes"] as [String: Any]).heldDnd, true)
    XCTAssertEqual(Model.sanitizeState(["heldDnd": true, "heldAwake": "yes"] as [String: Any]).heldAwake, false)
    // A number is not a boolean.
    XCTAssertEqual(Model.sanitizeState(["heldDnd": 1]).heldDnd, false)
  }

  func testRestoredBreakUsesItsOwnTimeLimit() {
    var raw: [String: Any] = ["phase": "break", "status": "paused",
                              "remainingMs": 90 * MIN, "plannedMs": 120 * MIN]
    let paused = Model.restore(raw, t0).timer
    XCTAssertEqual(paused.remainingMs, 60 * MIN)
    XCTAssertEqual(paused.plannedMs, 60 * MIN)
    raw["status"] = "running"
    raw["endsAt"] = t0 + 61 * MIN
    XCTAssertEqual(Model.restore(raw, t0).timer, .idle(.rest))
    raw["endsAt"] = t0 + 60 * MIN
    XCTAssertEqual(Model.restore(raw, t0).timer.status, .running)
    raw["phase"] = "focus"
    raw["endsAt"] = t0 + 120 * MIN
    XCTAssertEqual(Model.restore(raw, t0).timer.status, .running)
  }

  func testBreakAdjustmentCannotExceedOneHour() {
    let rest = Model.begin(.idle(.rest), RipeSettings(), t0)
    let extended = Model.adjust(rest, 120 * MIN, t0)
    XCTAssertEqual(extended.endsAt, t0 + 60 * MIN)
    XCTAssertEqual(extended.plannedMs, 60 * MIN)
  }

  func testDamagedStateIsSurvived() {
    // A deadline centuries away, or not a number at all, never reaches the clock.
    let far: [String: Any] = ["phase": "break", "status": "running", "endsAt": 1e300, "plannedMs": 5 * MIN]
    let back = Model.restore(far, t0)
    XCTAssertEqual(back.timer, .idle(.rest))
    XCTAssertNil(back.missed)
    XCTAssertEqual(Model.clock(1e300), "99:59:59")
    XCTAssertEqual(Model.clock(.infinity), "00:00")
    XCTAssertEqual(Model.clock(.nan), "00:00")
    XCTAssertEqual(Model.clock(-5), "00:00")
    // A session that ended long ago is reported once, not replayed.
    let old: [String: Any] = ["phase": "focus", "status": "running", "endsAt": -1e12, "plannedMs": 25 * MIN]
    XCTAssertEqual(Model.restore(old, t0).timer, .idle(.rest))
  }

  func testFocusQuitActions() {
    func decide(_ held: Bool, pending: Bool = false, uncertain: Bool = false,
                attempted: Bool = false, expired: Bool = false) -> FocusQuitAction {
      focusQuitAction(held: held, pending: pending, uncertain: uncertain,
                      offAttempted: attempted, expired: expired)
    }
    XCTAssertEqual(decide(false), .finish)
    XCTAssertEqual(decide(false, pending: true), .waitForResult)
    XCTAssertEqual(decide(true), .requestOff)
    XCTAssertEqual(decide(true, pending: true, attempted: true), .waitForResult)
    XCTAssertEqual(decide(false, attempted: true), .finish)
    XCTAssertEqual(decide(true, attempted: true), .finishWithWarning)
    XCTAssertEqual(decide(false, uncertain: true), .finishWithWarning)
    XCTAssertEqual(decide(false, pending: true, expired: true), .finishWithWarning)
    XCTAssertEqual(decide(true, expired: true), .finishWithWarning)
    // Old state files have no uncertainty flag: it reads as false.
    XCTAssertEqual(Model.sanitizeState(["heldDnd": true] as [String: Any]).dndUncertain, false)
    XCTAssertEqual(Model.sanitizeState(["dndUncertain": true] as [String: Any]).dndUncertain, true)
  }

  func testStateFromDisk() throws {
    let json = #"{"phase":"break","status":"paused","endsAt":0,"remainingMs":120000,"plannedMs":300000,"heldDnd":true}"#
    let raw = try JSONSerialization.jsonObject(with: Data(json.utf8))
    let state = Model.sanitizeState(raw)
    XCTAssertEqual(state.phase, .rest)
    XCTAssertEqual(state.status, .paused)
    XCTAssertEqual(state.remainingMs, 2 * MIN)
    XCTAssertEqual(state.heldDnd, true)
    let settings = Model.sanitizeSettings(try JSONSerialization.jsonObject(with: Data(#"{"keepAwake":1,"chime":false}"#.utf8)))
    XCTAssertEqual(settings.keepAwake, false)
    XCTAssertEqual(settings.chime, false)
  }

  func testMixes() {
    var mixed = Model.sanitizeSettings(["active": ["rain", "fireplace"], "levels": ["rain": 0.4, "wind": 0.9]] as [String: Any])
    mixed = Model.withMix(mixed, "  Rainy   café ")
    XCTAssertEqual(mixed.mixes, [Mix(name: "Rainy café", active: ["rain", "fireplace"], levels: ["rain": 0.4, "fireplace": 0.6])])
    XCTAssertEqual(Model.currentMix(mixed), 0)

    // The same name, in any case, replaces instead of piling up.
    var changed = mixed
    changed.active = ["rain"]
    mixed = Model.withMix(changed, "rainy CAFÉ")
    XCTAssertEqual(mixed.mixes.count, 1)
    XCTAssertEqual(mixed.mixes[0].active, ["rain"])

    // Loading a mix restores its sounds and keeps other sounds' levels.
    var elsewhere = mixed
    elsewhere.active = ["wind"]
    elsewhere.levels = ["wind": 0.9, "rain": 1]
    let loaded = Model.withMixLoaded(elsewhere, "Rainy café")
    XCTAssertEqual(loaded.active, ["rain"])
    XCTAssertEqual(loaded.levels, ["wind": 0.9, "rain": 0.4])
    var louder = loaded
    louder.levels = ["rain": 0.8]
    XCTAssertNil(Model.currentMix(louder))
    XCTAssertEqual(Model.withoutMix(mixed, "RAINY café").mixes.count, 0)

    // Nothing picked, or no name: nothing saved.
    XCTAssertEqual(Model.withMix(Model.sanitizeSettings([String: Any]()), "Empty").mixes.count, 0)
    XCTAssertEqual(Model.withMix(mixed, "   ").mixes.count, 1)
  }

  func testMixesFromDiskAreBounded() {
    var many: [[String: Any]] = []
    for i in 0..<20 { many.append(["name": "Mix \(i)", "active": ["rain"]]) }
    XCTAssertEqual(Model.sanitizeSettings(["mixes": many]).mixes.count, Model.maxMixes)

    let rough = Model.sanitizeSettings(["mixes": [
      ["name": "<img src=x>\n" + String(repeating: "y", count: 80), "active": ["rain", "<b>"], "levels": ["rain": 7]] as [String: Any],
      ["name": "none", "active": [String]()] as [String: Any],
      ["name": 4, "active": ["rain"]] as [String: Any],
      NSNull(),
      ["name": "A", "active": ["rain"]] as [String: Any],
      ["name": "a", "active": ["wind"]] as [String: Any],
    ] as [Any]]).mixes
    XCTAssertEqual(rough.count, 2)
    XCTAssertEqual(rough[0].name.count, 24)
    XCTAssertFalse(rough[0].name.contains("\n"))
    XCTAssertEqual(rough[0].active, ["rain"])
    XCTAssertEqual(rough[0].levels, ["rain": 1])
    XCTAssertEqual(rough[1].name, "A")
  }

  func testNewOptionsAreOffUntilAskedFor() {
    XCTAssertEqual(Model.sanitizeSettings([String: Any]()).focusDnd, false)
    XCTAssertEqual(Model.sanitizeSettings(["keepAwake": true, "focusDnd": "yes"] as [String: Any]).keepAwake, true)
    XCTAssertEqual(Model.sanitizeSettings(["keepAwake": true, "focusDnd": "yes"] as [String: Any]).focusDnd, false)
  }
}
