import XCTest
import RipeCore

/// The shortcut runner, driven by /bin/sh in place of /usr/bin/shortcuts:
/// whatever the child does, the result comes back once and on time.
final class ShortcutRunTests: XCTestCase {
  let shell = URL(fileURLWithPath: "/bin/sh")

  private func run(_ script: String, capture: Bool = true, timeout: TimeInterval = 1,
                   file: StaticString = #filePath, line: UInt = #line) -> (ShortcutOutcome, TimeInterval) {
    let done = expectation(description: "completion")
    var outcome: ShortcutOutcome?
    var calls = 0
    let began = Date()
    var took: TimeInterval = 0
    let runner = ShortcutRun(["-c", script], capture: capture, timeout: timeout, executable: shell) { result in
      XCTAssertTrue(Thread.isMainThread, file: file, line: line)
      calls += 1
      outcome = result
      took = Date().timeIntervalSince(began)
      done.fulfill()
    }
    runner.start()
    withExtendedLifetime(runner) { wait(for: [done], timeout: timeout + 5) }
    // A second completion would arrive here, after the first.
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    XCTAssertEqual(calls, 1, "completion must be called exactly once", file: file, line: line)
    return (outcome ?? .notRun, took)
  }

  func testSuccessCapturesOutput() {
    XCTAssertEqual(run("printf 'Ripe Focus On\\nRipe Focus Off\\n'").0, .succeeded("Ripe Focus On\nRipe Focus Off\n"))
    XCTAssertEqual(run("exit 0", capture: false).0, .succeeded(""))
  }

  func testFailureIsUnknown() {
    XCTAssertEqual(run("exit 3").0, .unknown)
  }

  func testMissingProgramIsNotRun() {
    let done = expectation(description: "completion")
    let runner = ShortcutRun([], capture: true, timeout: 1,
                             executable: URL(fileURLWithPath: "/nonexistent/shortcuts")) { result in
      XCTAssertEqual(result, .notRun)
      done.fulfill()
    }
    runner.start()
    withExtendedLifetime(runner) { wait(for: [done], timeout: 3) }
  }

  func testAStalledChildIsCutOffOnTime() {
    let (outcome, took) = run("sleep 30", timeout: 1)
    XCTAssertEqual(outcome, .unknown)
    XCTAssertLessThan(took, 2.5)
  }

  func testOutputLeftOpenCannotHoldItUp() {
    // The child exits at once, but a grandchild keeps its output open.
    let (outcome, took) = run("(sleep 30) & echo partial; exit 0", timeout: 1)
    XCTAssertEqual(outcome, .unknown)
    XCTAssertLessThan(took, 2.5)
  }

  func testTooMuchOutputIsAFailure() {
    XCTAssertEqual(run("head -c 1000000 /dev/zero", timeout: 5).0, .unknown)
  }

  func testCancelledRunsReportNothing() {
    var called = false
    let runner = ShortcutRun(["-c", "sleep 30"], capture: true, timeout: 1, executable: shell) { _ in called = true }
    runner.start()
    runner.cancel()
    RunLoop.main.run(until: Date().addingTimeInterval(1.6))
    XCTAssertFalse(called)
  }

  func testCancelDropsAResultAlreadyQueuedOnMain() {
    var called = false
    let run = ShortcutRun([], capture: false, timeout: 1,
                          executable: URL(fileURLWithPath: "/nonexistent/shortcuts")) { _ in called = true }
    run.start()
    run.cancel()
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    XCTAssertFalse(called)
  }

  func testRunnersReleaseAfterDiscoverySwitchFailureTimeoutAndCancellation() {
    for (script, capture, cancel) in [("echo ready", true, false), ("exit 0", false, false),
                                      ("exit 1", true, false), ("exec sleep 3", true, false),
                                      ("exec sleep 3", true, true)] {
      let id = UUID()
      let done = expectation(description: "result")
      weak var released: ShortcutRun?
      do {
        let runner = ShortcutRun(["-c", script], capture: capture, timeout: 0.5,
                                 executable: shell, id: id) { _ in
          XCTAssertFalse(cancel)
          done.fulfill()
        }
        released = runner
        runner.start()
        if cancel {
          runner.cancel()
          done.fulfill()
        }
        withExtendedLifetime(runner) { wait(for: [done], timeout: 4) }
      }
      RunLoop.main.run(until: Date().addingTimeInterval(0.2))
      XCTAssertNil(released)
    }
  }
}
