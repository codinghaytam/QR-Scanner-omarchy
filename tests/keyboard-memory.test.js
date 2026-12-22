const assert = require("node:assert")
const { decide, isTyped, eventKeyboard } = require("../plugins/keyboard-memory/Memory.js")

const keyboard = (name, index, layout = "fr,us", variant = ",") =>
  ({ name, layout, variant, active_layout_index: index })
const seat = (...keyboards) => JSON.stringify({ keyboards })

// A new session starts on French, and goes back to the saved layout.
assert.deepStrictEqual(decide(seat(keyboard("kbd", 0), keyboard("power-button", 0)), "us", [], "").move,
  [{ name: "kbd", index: 1 }, { name: "power-button", index: 1 }])
// Also when Hyprland reported the first layout as a switch on the way.
let next = decide(seat(keyboard("kbd", 0)), "us", [], "kbd")
assert.strictEqual(next.save, "us")
assert.strictEqual(next.move.length, 1)
// A switch is saved, back to the first layout too.
next = decide(seat(keyboard("kbd", 1), keyboard("other", 0)), "fr", ["kbd", "other"], "kbd")
assert.deepStrictEqual([next.save, next.move], ["us", []])
assert.strictEqual(decide(seat(keyboard("kbd", 0)), "us", ["kbd"], "kbd").save, "fr")
// A keyboard that is plugged in follows the others, and saves nothing.
next = decide(seat(keyboard("kbd", 1), keyboard("usb", 0)), "us", ["kbd"], "usb")
assert.deepStrictEqual([next.save, next.move], ["us", [{ name: "usb", index: 1 }]])
assert.deepStrictEqual(next.known, ["kbd", "usb"])
// The layout is kept by name, so a new order still finds it.
assert.deepStrictEqual(decide(seat(keyboard("kbd", 0, "de,us,us", ",,dvorak")), "us:dvorak", [], "").move,
  [{ name: "kbd", index: 2 }])
// A layout that was removed moves nothing.
assert.deepStrictEqual(decide(seat(keyboard("kbd", 0, "fr", "")), "us", [], "").move, [])
// The first run keeps what is active.
next = decide(seat(keyboard("kbd", 1)), "", [], "")
assert.deepStrictEqual([next.save, next.move], ["us", []])
// Unusable readings.
assert.strictEqual(decide("not json", "us", [], ""), null)
assert.strictEqual(decide(seat(keyboard("power-button", 0)), "us", [], ""), null)
assert.strictEqual(eventKeyboard("kbd,English (US)"), "kbd")
assert.ok(!isTyped("hl-virtual-keyboard-fcitx5"))
console.log("keyboard memory ok")
