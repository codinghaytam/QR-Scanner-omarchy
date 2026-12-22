// Logic for the Keyboard Memory plugin. It uses no Qt so node can test it.
// A layout key is "layout" or "layout:variant", for example "fr" or "us:dvorak".

// The devices that report as keyboards but that nobody types on.
var UNTYPED = /^(hl-virtual-keyboard|power-button|sleep-button|lid-switch|video-bus)|(-wmi-hotkeys|-wireless-radio-control|-\(avrcp\))(-\d+)?$/

function isTyped(name) { return !!name && !UNTYPED.test(name) }

function eventKeyboard(data) { return String(data || "").split(",")[0] }

function layoutKeys(keyboard) {
  var variants = String(keyboard.variant || "").split(",")
  return String(keyboard.layout || "").split(",").map(function (name, i) {
    return name + (variants[i] ? ":" + variants[i] : "")
  })
}

// What to do after reading `hyprctl -j devices`.
//   saved     the layout to keep, or "" before the first switch
//   known     the typed keyboards of the last reading
//   switched  the keyboard whose layout changed, or ""
// Returns the layout to save, the keyboards to put back on it, and the
// keyboards to know next time, or null when the reading is unusable.
function decide(text, saved, known, switched) {
  var all
  try { all = JSON.parse(text).keyboards } catch (e) { return null }
  if (!Array.isArray(all)) return null
  var typed = all.filter(function (k) { return isTyped(k.name) && k.layout })
  if (typed.length === 0) return null
  var names = typed.map(function (k) { return k.name })
  var result = { save: saved, known: names, move: [] }

  // A new keyboard starts on the first layout, which nobody chose. The first
  // reading of a session finds only new ones.
  var arrived = names.some(function (name) { return known.indexOf(name) === -1 })
  var source = typed.filter(function (k) { return k.name === switched })[0]
  if (source && !arrived) {
    result.save = layoutKeys(source)[source.active_layout_index || 0] || saved
    return result
  }
  if (saved === "") {
    result.save = layoutKeys(typed[0])[typed[0].active_layout_index || 0] || ""
    return result
  }
  // A keyboard without the saved layout stays as it is.
  all.forEach(function (k) {
    var index = layoutKeys(k).indexOf(saved)
    if (k.name && index !== -1 && index !== (k.active_layout_index || 0)) result.move.push({ name: k.name, index: index })
  })
  return result
}

if (typeof module !== "undefined") module.exports = { isTyped: isTyped, eventKeyboard: eventKeyboard, decide: decide }
