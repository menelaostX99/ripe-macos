import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// How a run of /usr/bin/shortcuts ended.
public enum ShortcutOutcome: Equatable {
  /// It ran and exited successfully, with what it printed.
  case succeeded(String)
  /// It never started, so it changed nothing.
  case notRun
  /// It started and then failed, or ran out of time: what it did is unknown.
  case unknown
}

/// One run of /usr/bin/shortcuts, bounded in time from the moment it is
/// launched. Output is read as it arrives, never with a blocking read, so a
/// child that keeps its output open cannot hold anything up. The completion
/// is called exactly once, on the main thread, unless the run is cancelled.
public final class ShortcutRun: @unchecked Sendable {
  /// More output than any list of shortcuts needs is treated as a failure.
  public static let outputLimit = 512 * 1024
  public static let shortcutsTool = URL(fileURLWithPath: "/usr/bin/shortcuts")

  public let id: UUID
  private let executable: URL
  private let arguments: [String]
  private let capture: Bool
  private let timeout: TimeInterval
  private let completion: (ShortcutOutcome) -> Void

  private let process = Process()
  private let pipe = Pipe()
  private let lock = NSLock()
  // Guarded by `lock`.
  private var output = Data()
  private var overflow = false
  private var reachedEOF = false
  private var exited = false
  private var done = false
  private var cancelled = false

  /// `executable` is the shortcuts tool unless a test stands in for it.
  public init(_ arguments: [String], capture: Bool, timeout: TimeInterval,
              executable: URL = ShortcutRun.shortcutsTool, id: UUID = UUID(),
              completion: @escaping (ShortcutOutcome) -> Void) {
    self.id = id
    self.executable = executable
    self.arguments = arguments
    self.capture = capture
    self.timeout = timeout
    self.completion = completion
  }

  public func start() {
    process.executableURL = executable
    process.arguments = arguments
    process.standardError = FileHandle.nullDevice
    process.standardInput = FileHandle.nullDevice
    if capture {
      process.standardOutput = pipe
    } else {
      process.standardOutput = FileHandle.nullDevice
      reachedEOF = true
    }
    process.terminationHandler = { [weak self] _ in self?.exitedNow() }

    // The deadline starts at launch and covers everything after it.
    let deadline = DispatchTime.now() + timeout
    do {
      try process.run()
    } catch {
      finish(.notRun)
      return
    }
    // The child has its own copy of the writing end; Ripe's must be closed
    // or the reader would never see the end of the output.
    if capture {
      try? pipe.fileHandleForWriting.close()
      readOutput()
    }
    DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: deadline) { [weak self] in
      self?.abortRun()
    }
  }

  /// Stops the run and drops its result: no completion will be called.
  public func cancel() {
    lock.lock()
    let wasDone = done
    cancelled = true
    done = true
    lock.unlock()
    if !wasDone && process.isRunning { process.terminate() }
  }

  private var active: Bool {
    lock.lock()
    defer { lock.unlock() }
    return !done
  }

  // A single background reader drains buffered data even if the child has
  // already closed its pipe. A bounded poll also handles inherited write
  // descriptors without retaining the runner until the last writer exits.
  private func readOutput() {
    let handle = pipe.fileHandleForReading
    DispatchQueue.global(qos: .utility).async { [weak self] in
      defer { try? handle.close() }
      var descriptor = pollfd(fd: handle.fileDescriptor, events: Int16(POLLIN), revents: 0)
      let capacity = 16384
      var buffer = [UInt8](repeating: 0, count: capacity)
      while self?.active == true {
        let ready = poll(&descriptor, 1, 100)
        if ready == 0 || (ready < 0 && errno == EINTR) { continue }
        guard ready > 0 else { self?.abortRun(); return }
        let count = read(descriptor.fd, &buffer, capacity)
        if count < 0 && (errno == EINTR || errno == EAGAIN) { continue }
        guard count >= 0 else { self?.abortRun(); return }
        if count == 0 { self?.reachedEnd(); return }
        self?.received(Data(buffer.prefix(count)))
      }
    }
  }

  private func received(_ chunk: Data) {
    lock.lock()
    if !overflow {
      output.append(chunk)
      if output.count > ShortcutRun.outputLimit {
        overflow = true
        output = Data()
      }
    }
    lock.unlock()
  }

  private func reachedEnd() {
    lock.lock()
    reachedEOF = true
    let ready = exited
    lock.unlock()
    if ready { settle() }
  }

  private func exitedNow() {
    lock.lock()
    exited = true
    let ready = reachedEOF
    lock.unlock()
    if ready { settle() }
  }

  /// Both the output and the process have ended.
  private func settle() {
    let succeeded = process.terminationReason == .exit && process.terminationStatus == 0
    lock.lock()
    let text = String(decoding: output, as: UTF8.self)
    let tooMuch = overflow
    lock.unlock()
    finish(succeeded && !tooMuch ? .succeeded(text) : .unknown)
  }

  private func abortRun() {
    finish(.unknown, terminate: true)
  }

  private func finish(_ outcome: ShortcutOutcome, terminate: Bool = false) {
    lock.lock()
    if done {
      lock.unlock()
      return
    }
    done = true
    lock.unlock()
    if terminate && process.isRunning { process.terminate() }
    // The main queue is served by AppKit's run loop in its common modes,
    // which include the one it waits in while an app is asked to quit.
    DispatchQueue.main.async { [self] in
      lock.lock()
      let deliver = !cancelled
      lock.unlock()
      if deliver { completion(outcome) }
    }
  }
}
