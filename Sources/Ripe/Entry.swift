import AppKit
import RipeCore

let commandNotification = Notification.Name("com.menelaostx99.ripe.command")
let replyNotification = Notification.Name("com.menelaostx99.ripe.reply")
let bundleID = "com.menelaostx99.ripe"
/// Whether the `ripe` command, and other apps in this login session, may
/// control Ripe. Off unless the user turns it on in Settings.
let localAutomationKey = "automation.local"

@main
enum RipeMain {
  @MainActor
  static func main() {
    let args = Array(CommandLine.arguments.dropFirst())
    // `Ripe toggle`, `Ripe status`, …: talk to the running app and leave.
    // (Launch Services may pass arguments of its own, which start with "-".)
    if let first = args.first, first == "-h" || first == "--help" || !first.hasPrefix("-") {
      exit(CommandLineClient.run(args))
    }

    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)

    // One Ripe at a time: a second copy opens the first one's panel instead.
    if let id = Bundle.main.bundleIdentifier,
       NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
      CommandLineClient.post(["reopen"], token: UUID().uuidString)
      exit(0)
    }

    let store = RipeStore(soundsDirectory: Paths.sounds)
    let controller = AppController(store: store)
    app.delegate = controller
    withExtendedLifetime(controller) {
      app.run()
    }
  }
}

/// Waits for the running app's answer to one command.
final class ReplyListener: NSObject {
  let token: String
  var output: String?

  init(token: String) {
    self.token = token
    super.init()
  }

  @objc func received(_ note: Notification) {
    guard note.object as? String == token else { return }
    output = note.userInfo?["output"] as? String ?? ""
  }
}

enum CommandLineClient {
  static let usage = """
    Usage: ripe <command> [arguments]

      panel                     open or close the panel
      toggle | start | pause    start or pause the timer
      skip                      skip to the other phase
      reset                     start the current phase over
      phase <focus|break>       switch phase
      minutes <focus|break> <n> the saved length: whole minutes, 1-180 for focus, 1-60 for break
      extend <n>                add (or with -n, take off) minutes, this session only
      mix <name>                load a saved mix (an unknown name is an error)
      option <name> <on|off>    autoBreaks, autoFocus, soundsWithFocus, focusDnd,
                                keepAwake, chime, overlay
      sounds                    play or stop the mix
      sound <name>              add or remove a sound (rain, storm, wind, …)
      volume <0-100>            the master volume
      timesup <focus|break>     show the time's-up screen
      dismiss                   close it
      status                    the timer's state, as JSON
      quit                      quit Ripe

    The ripe command works only once "Allow the ripe command and other apps to
    control Ripe" is on in Ripe's Settings.

    ripe://panel opens the panel. Turn on timer links in Settings to also allow
    toggle, start, pause, skip, reset, phase and extend as links. Any app or
    web page can open a link, and starting or stopping the timer can also
    change sounds, Do Not Disturb and the display, as your settings say.
    """

  static func run(_ args: [String]) -> Int32 {
    if ["help", "--help", "-h"].contains(args[0]) {
      print(usage)
      return 0
    }
    // Asked first, so "not running" is known and not guessed from silence.
    let me = ProcessInfo.processInfo.processIdentifier
    let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
      .contains { $0.processIdentifier != me }
    if !running {
      FileHandle.standardError.write(Data("Ripe is not running. Open it with: open -a Ripe\n".utf8))
      return 1
    }
    let token = UUID().uuidString
    let listener = ReplyListener(token: token)
    let center = DistributedNotificationCenter.default()
    center.addObserver(listener, selector: #selector(ReplyListener.received(_:)), name: replyNotification,
                       object: nil, suspensionBehavior: .deliverImmediately)
    post(args, token: token)

    let deadline = Date().addingTimeInterval(3)
    while listener.output == nil && Date() < deadline {
      _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
    }
    center.removeObserver(listener)

    guard let output = listener.output else {
      FileHandle.standardError.write(Data("Ripe is running but did not answer in time.\n".utf8))
      return 3
    }
    if output.hasPrefix("error:") {
      FileHandle.standardError.write(Data((output + "\n").utf8))
      return 2
    }
    if !output.isEmpty { print(output) }
    return 0
  }

  static func post(_ args: [String], token: String) {
    let message: [String: Any] = ["token": token, "args": args]
    guard let data = try? JSONSerialization.data(withJSONObject: message) else { return }
    DistributedNotificationCenter.default().postNotificationName(
      commandNotification, object: String(decoding: data, as: UTF8.self), userInfo: nil, deliverImmediately: true)
  }
}
