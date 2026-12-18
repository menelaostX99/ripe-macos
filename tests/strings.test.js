// node tests/strings.test.js
// Every catalog is valid JSON, translates only keys English has, keeps each
// %1 and %2 placeholder, gives every plural an "other" form, keeps the
// shortcut names exact, and every key the app asks for exists.
const fs = require("fs")
const path = require("path")
const assert = require("assert")

const root = path.join(__dirname, "..")
const dir = path.join(root, "i18n")
const read = file => JSON.parse(fs.readFileSync(path.join(dir, file), "utf8"))
const en = read("en.json")
const holders = value => ["%1", "%2"].filter(p => JSON.stringify(value).includes(p)).join()

for (const file of fs.readdirSync(dir).filter(f => f.endsWith(".json"))) {
  const catalog = read(file)
  for (const key of Object.keys(catalog)) {
    assert.ok(key in en, `${file}: ${key} is not in en.json`)
    assert.strictEqual(holders(catalog[key]), holders(en[key]), `${file}: ${key} placeholders`)
    if (typeof catalog[key] === "object") assert.strictEqual(typeof catalog[key].other, "string", `${file}: ${key} needs "other"`)
    else assert.ok(typeof catalog[key] === "string" && catalog[key].length > 0, `${file}: ${key} is empty`)
  }
  assert.ok(!/omarchy/i.test(JSON.stringify(catalog)), `${file} mentions Omarchy`)
  assert.ok(catalog["dnd.setup"].includes("Ripe Focus On") && catalog["dnd.setup"].includes("Ripe Focus Off"),
    `${file}: dnd.setup must name the shortcuts exactly`)
}

// The first argument of each L.t(…) / L.tn(…): every string literal in it
// is a key, except one ending in "." (a family, checked below).
const sources = path.join(root, "Sources", "Ripe")
const used = new Set()
for (const file of fs.readdirSync(sources).filter(f => f.endsWith(".swift"))) {
  const text = fs.readFileSync(path.join(sources, file), "utf8")
  for (const m of text.matchAll(/L\.tn?\(/g)) {
    let depth = 0, i = m.index + m[0].length, arg = ""
    for (; i < text.length; i++) {
      const ch = text[i]
      if (ch === "(") depth++
      else if (ch === ")") { if (depth === 0) break; depth-- }
      else if (ch === "," && depth === 0) break
      arg += ch
    }
    for (const lit of arg.matchAll(/"([^"]+)"/g)) if (!lit[1].endsWith(".")) used.add(lit[1])
  }
}
const phases = ["focus", "break"]
const families = [
  ...phases.map(p => "phase." + p), ...phases.map(p => "state." + p), ...phases.map(p => "action.skip." + p),
  ...phases.map(p => "missed." + p),
  ...["rain", "storm", "wind", "waves", "stream", "birds", "summer-night", "fireplace", "coffee-shop", "city",
    "train", "boat", "white-noise", "pink-noise"].map(s => "sound." + s),
  ...["autoBreaks", "autoFocus", "soundsWithFocus", "focusDnd", "keepAwake", "chime", "overlay"].map(f => "option." + f),
  ...["toggle", "one", "five", "reset", "type"].map(k => "key." + k),
]
for (const key of [...used, ...families]) assert.ok(key in en, `the app asks for "${key}", which en.json lacks`)
assert.ok(used.size > 40, `only ${used.size} keys found in the Swift sources`)

console.log("strings: ok (" + used.size + " keys used)")
