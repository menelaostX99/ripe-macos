import XCTest
import RipeCore

final class FocusControlTests: XCTestCase {
  private let running = RipeTimer(phase: .focus, status: .running, endsAt: 60000,
                                  remainingMs: 0, plannedMs: 60000)

  private func unsettled() throws -> FocusControl {
    var control = FocusControl()
    let request = try XCTUnwrap(control.begin(.on, inSession: true) { _ in true })
    XCTAssertTrue(control.complete(request.id, outcome: .unknown))
    XCTAssertTrue(control.uncertain)
    return control
  }

  func testManualOffDoesNotClaimOwnershipOrRestartFocus() throws {
    var control = try unsettled()
    let off = try XCTUnwrap(control.begin(.manualOff, inSession: true) { fields in
      XCTAssertEqual(fields["heldDnd"], false)
      XCTAssertEqual(fields["dndUncertain"], true)
      return true
    })
    XCTAssertNil(control.begin(.manualOff, inSession: true) { _ in true })
    XCTAssertTrue(control.complete(off.id, outcome: .succeeded("")))
    XCTAssertFalse(control.held)
    XCTAssertFalse(control.uncertain)
    XCTAssertNil(control.automatic(wanted: true, ready: true))
    XCTAssertNil(control.automatic(wanted: false, ready: true))
    control.updateSession(.idle(.rest))
    XCTAssertEqual(control.automatic(wanted: true, ready: true), .on)
  }

  func testLeaveAloneSurvivesPauseRestartAndResume() throws {
    var control = try unsettled()
    control.leaveAlone(inSession: true)
    XCTAssertNil(control.automatic(wanted: true, ready: true))
    control.updateSession(Model.pause(running, 10000))
    let bytes = try JSONSerialization.data(withJSONObject: control.fields)
    let record = try JSONSerialization.jsonObject(with: bytes)
    control = FocusControl(restoring: Model.sanitizeState(record))
    control.updateSession(running)
    XCTAssertTrue(control.suppressed)
    XCTAssertNil(control.automatic(wanted: true, ready: true))
    control.reenable()
    XCTAssertEqual(control.automatic(wanted: true, ready: true), .on)
  }

  func testFailureOfManualOffLeavesBothChoicesAvailable() throws {
    for failure in [ShortcutOutcome.unknown, .notRun] {
      var control = try unsettled()
      let off = try XCTUnwrap(control.begin(.manualOff, inSession: true) { _ in true })
      XCTAssertTrue(control.complete(off.id, outcome: failure))
      XCTAssertFalse(control.held)
      XCTAssertTrue(control.uncertain)
      XCTAssertNil(control.automatic(wanted: true, ready: true))
      control.leaveAlone(inSession: false)
      XCTAssertFalse(control.uncertain)
      XCTAssertFalse(control.suppressed)
    }
  }

  func testRestartDuringEitherSwitchBeforeAndAfterExpiry() throws {
    var control = FocusControl()
    for command in [FocusControl.Command.on, .off] {
      var disk = [String: Bool]()
      let request = try XCTUnwrap(control.begin(command, inSession: true) { fields in
        disk = fields
        return true
      })
      XCTAssertEqual(disk, control.fields)
      XCTAssertEqual(disk["dndUncertain"], true)
      XCTAssertFalse(control.uncertain)
      var raw: [String: Any] = ["phase": "focus", "status": "running", "endsAt": 60000,
                                "plannedMs": 60000]
      for (key, value) in disk { raw[key] = value }
      let data = try JSONSerialization.data(withJSONObject: raw)
      let record = try JSONSerialization.jsonObject(with: data)
      for now in [10000.0, 70000.0] {
        var restored = FocusControl(restoring: Model.sanitizeState(record))
        let timer = Model.restore(record, now).timer
        restored.updateSession(timer)
        XCTAssertTrue(restored.uncertain)
        XCTAssertNil(restored.automatic(wanted: timer.status == .running, ready: true))
        XCTAssertNil(restored.begin(.off, inSession: false) { _ in true })
      }
      XCTAssertTrue(control.complete(request.id, outcome: .succeeded("")))
      XCTAssertEqual(control.fields["dndUncertain"], false)
    }
  }

  func testStaleClaimFromOldVersionRequiresConfirmation() {
    let old = Model.sanitizeState(["heldDnd": true] as [String: Any])
    var control = FocusControl(restoring: old)
    XCTAssertTrue(control.uncertain)
    XCTAssertNil(control.automatic(wanted: false, ready: true))
    control.leaveAlone(inSession: true)
    XCTAssertFalse(control.held)
    XCTAssertNil(control.automatic(wanted: true, ready: true))
    control.updateSession(.idle(.focus))
    XCTAssertEqual(control.automatic(wanted: true, ready: true), .on)
  }

  func testFailedWritePreventsLaunch() throws {
    var control = FocusControl()
    XCTAssertNil(control.begin(.on, inSession: true) { _ in false })
    XCTAssertNil(control.pending)
    XCTAssertTrue(control.uncertain)
    XCTAssertNil(control.automatic(wanted: true, ready: true))
    XCTAssertNil(control.begin(.manualOff, inSession: true) { _ in false })
    XCTAssertTrue(control.uncertain)
    XCTAssertFalse(control.held)
  }

  func testNoOverlappingOrStaleRequestsAndNormalCleanup() throws {
    var control = FocusControl()
    XCTAssertNil(control.automatic(wanted: true, ready: false))
    XCTAssertNil(control.begin(.off, inSession: false) { _ in true })
    let on = try XCTUnwrap(control.begin(.on, inSession: true) { _ in true })
    XCTAssertNil(control.automatic(wanted: false, ready: true))
    XCTAssertFalse(control.complete(UUID(), outcome: .unknown))
    XCTAssertTrue(control.complete(on.id, outcome: .succeeded("")))
    XCTAssertEqual(control.automatic(wanted: false, ready: false), .off)
    let off = try XCTUnwrap(control.begin(.off, inSession: false) { _ in true })
    XCTAssertFalse(control.complete(on.id, outcome: .succeeded("")))
    XCTAssertTrue(control.complete(off.id, outcome: .succeeded("")))
    XCTAssertNil(control.automatic(wanted: false, ready: true))
    XCTAssertFalse(FocusControl(restoring: Model.sanitizeState(control.fields)).uncertain)
  }

  func testQuitDeadlineInvalidatesLateResult() throws {
    var control = FocusControl()
    let on = try XCTUnwrap(control.begin(.on, inSession: true) { _ in true })
    control.interrupt()
    XCTAssertFalse(control.complete(on.id, outcome: .succeeded("")))
    XCTAssertFalse(control.held)
    XCTAssertTrue(control.uncertain)
    XCTAssertNil(control.automatic(wanted: false, ready: true))
  }
}
