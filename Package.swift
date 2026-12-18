// swift-tools-version:5.9
import PackageDescription

let package = Package(
  name: "Ripe",
  platforms: [.macOS(.v13)],
  targets: [
    // stb_vorbis (public domain), for Blanket's Ogg Vorbis sounds.
    .target(
      name: "CVorbis",
      path: "Sources/CVorbis",
      cSettings: [.define("STB_VORBIS_NO_PUSHDATA_API")]
    ),
    // The timer's rules and the translation catalogs: no AppKit, tested.
    .target(
      name: "RipeCore",
      path: "Sources/RipeCore"
    ),
    .executableTarget(
      name: "Ripe",
      dependencies: ["RipeCore", "CVorbis"],
      path: "Sources/Ripe"
    ),
    .testTarget(
      name: "RipeCoreTests",
      dependencies: ["RipeCore"],
      path: "Tests/RipeCoreTests"
    ),
  ]
)

// Linux can exercise the same core tests without AppKit or the macOS audio decoder.
#if os(Linux)
package.targets.removeAll { $0.name == "Ripe" || $0.name == "CVorbis" }
#endif
