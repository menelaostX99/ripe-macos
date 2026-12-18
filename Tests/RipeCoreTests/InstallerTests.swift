import Foundation
import XCTest

final class InstallerTests: XCTestCase {
  func testInstallAndRollbackInTemporaryDirectory() throws {
    let root = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.currentDirectoryURL = root
    process.arguments = ["tests/install.test.sh"]
    try process.run()
    process.waitUntilExit()
    XCTAssertEqual(process.terminationStatus, 0)
  }
}
