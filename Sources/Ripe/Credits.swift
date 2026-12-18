import AppKit

/// The About panel's credits: every recording in the soundscape, with its
/// recordist, its source and its licence, as the Creative Commons licences
/// ask of anyone who passes the recordings on.
enum Credits {
  private struct Recording {
    let sound: String
    let author: String
    let source: String
    let license: String
    let edited: Bool
  }

  private static let recordings: [Recording] = [
    Recording(sound: "rain", author: "alex36917", source: "https://freesound.org/people/alex36917/sounds/524605/", license: "CC BY", edited: true),
    Recording(sound: "storm", author: "Digifish music", source: "https://freesound.org/people/digifishmusic/sounds/41739/", license: "CC BY", edited: true),
    Recording(sound: "wind", author: "felix.blume", source: "https://freesound.org/people/felix.blume/sounds/217506/", license: "CC0", edited: true),
    Recording(sound: "waves", author: "Luftrum", source: "https://freesound.org/people/Luftrum/sounds/48412/", license: "CC BY", edited: true),
    Recording(sound: "stream", author: "gluckose", source: "https://freesound.org/people/gluckose/sounds/333987/", license: "CC0", edited: false),
    Recording(sound: "birds", author: "kvgarlic", source: "https://freesound.org/people/kvgarlic/sounds/156826/", license: "CC0", edited: true),
    Recording(sound: "summer-night", author: "Lisa Redfern", source: "https://soundbible.com/2083-Crickets-Chirping-At-Night.html", license: "public", edited: false),
    Recording(sound: "fireplace", author: "ezwa", source: "https://soundbible.com/1543-Fireplace.html", license: "public", edited: false),
    Recording(sound: "coffee-shop", author: "stephan", source: "https://soundbible.com/1664-Restaurant-Ambiance.html", license: "public", edited: false),
    Recording(sound: "city", author: "gezortenplotz", source: "https://freesound.org/people/gezortenplotz/sounds/44796/", license: "CC BY", edited: true),
    Recording(sound: "train", author: "SDLx", source: "https://freesound.org/people/SDLx/sounds/259988/", license: "CC BY 3.0", edited: false),
    Recording(sound: "boat", author: "Falcet", source: "https://freesound.org/people/Falcet/sounds/439365/", license: "CC0", edited: true),
    Recording(sound: "white-noise", author: "Jorge Stolfi", source: "https://commons.wikimedia.org/w/index.php?title=File%3AWhite-noise-sound-20sec-mono-44100Hz.ogg", license: "CC BY-SA", edited: false),
    Recording(sound: "pink-noise", author: "Omegatron", source: "https://es.wikipedia.org/wiki/Archivo:Pink_noise.ogg", license: "CC BY-SA", edited: false),
  ]

  /// Blanket names no version for most of the licences, so those link to
  /// the Creative Commons list rather than guess one.
  private static let licenses: [String: String] = [
    "CC0": "https://creativecommons.org/publicdomain/zero/1.0/",
    "CC BY": "https://creativecommons.org/licenses/",
    "CC BY 3.0": "https://creativecommons.org/licenses/by/3.0/",
    "CC BY-SA": "https://creativecommons.org/licenses/",
  ]

  static func text() -> NSAttributedString {
    let center = NSMutableParagraphStyle()
    center.alignment = .center
    center.paragraphSpacing = 2
    let body: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
      .foregroundColor: NSColor.labelColor,
      .paragraphStyle: center,
    ]
    let quiet = body.merging([.foregroundColor: NSColor.secondaryLabelColor]) { _, new in new }

    let out = NSMutableAttributedString()
    func add(_ text: String, _ attributes: [NSAttributedString.Key: Any], link: String? = nil) {
      var styled = attributes
      if let link = link, let url = URL(string: link) { styled[.link] = url }
      out.append(NSAttributedString(string: text, attributes: styled))
    }

    add(L.t("about.sounds") + "\n", body, link: "https://github.com/rafaelmardojai/blanket")
    add("\n", body)
    for recording in recordings {
      add(L.t("sound." + recording.sound) + " · ", quiet)
      add(recording.author, body, link: recording.source)
      if recording.edited { add(" · " + L.t("about.edited", "Porrumentzio"), quiet) }
      add(" · ", quiet)
      if recording.license == "public" {
        add(L.t("about.publicDomain") + "\n", quiet)
      } else {
        add(recording.license + "\n", quiet, link: licenses[recording.license])
      }
    }
    add("\n" + L.t("about.decoder"), quiet, link: "https://github.com/nothings/stb")
    return out
  }
}
