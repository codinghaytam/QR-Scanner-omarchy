// Logic for the Quick Switch widget. It uses no Qt so node can test it.
// A layout key is "layout" or "layout:variant", for example "fr" or "us:dvorak".

// XKB drops every layout after the fourth without an error.
var MAX_LAYOUTS = 4

var FAMILIES = {
  us: "QWERTY", gb: "QWERTY", es: "QWERTY", it: "QWERTY", pt: "QWERTY", br: "QWERTY",
  nl: "QWERTY", dk: "QWERTY", no: "QWERTY", se: "QWERTY", fi: "QWERTY", latam: "QWERTY",
  pl: "QWERTY", ca: "QWERTY", ie: "QWERTY",
  fr: "AZERTY", be: "AZERTY",
  de: "QWERTZ", ch: "QWERTZ", at: "QWERTZ", "ch:fr": "QWERTZ", hu: "QWERTZ", cz: "QWERTZ"
}

var POPULAR = ["us", "fr", "de", "gb", "es", "us:dvorak", "us:colemak", "fr:bepo", "ara", "us:intl"]

var VARIANT_LABELS = [["colemak", "CMK"], ["dvorak", "DVK"], ["bepo", "BÉP"], ["workman", "WKM"]]
var LAYOUT_LABELS = { ara: "AR", latam: "LAT" }

// The devices that report as keyboards but that nobody types on.
var UNTYPED = /^(hl-virtual-keyboard|power-button|sleep-button|lid-switch|video-bus)|(-wmi-hotkeys|-wireless-radio-control|-\(avrcp\))(-\d+)?$/

function layoutKeys(layout, variant) {
  var variants = String(variant || "").split(",")
  return String(layout || "").split(",").filter(function (name) { return name !== "" })
    .map(function (name, i) { return name + (variants[i] ? ":" + variants[i] : "") })
}

function shortLabel(key) {
  var parts = String(key || "").split(":")
  var variant = parts[1] || ""
  for (var i = 0; i < VARIANT_LABELS.length; i++)
    if (variant.indexOf(VARIANT_LABELS[i][0]) !== -1) return VARIANT_LABELS[i][1]
  return LAYOUT_LABELS[parts[0]] || parts[0].substring(0, 3).toUpperCase()
}

// Labels for a set of layouts. Layouts that would read the same get a number.
function labels(keys) {
  var names = keys.map(shortLabel)
  return names.map(function (name, i) {
    if (names.indexOf(name) === names.lastIndexOf(name)) return name
    return name + (names.slice(0, i).filter(function (other) { return other === name }).length + 1)
  })
}

// Reads `hyprctl -j devices`. Returns null when the reading is unusable.
function readKeyboards(text, typedName) {
  var all
  try { all = JSON.parse(text).keyboards } catch (e) { return null }
  if (!Array.isArray(all)) return null
  var typed = all.filter(function (k) { return !UNTYPED.test(String(k.name || "")) })
  if (typed.length === 0) typed = all
  if (typed.length === 0) return null
  var chosen = typed.filter(function (k) { return k.name === typedName })[0]
    || typed.reduce(function (a, b) { return (b.active_layout_index || 0) > (a.active_layout_index || 0) ? b : a })
  var keys = layoutKeys(chosen.layout, chosen.variant)
  if (keys.length === 0) return null
  return {
    keys: keys,
    index: Math.min(chosen.active_layout_index || 0, keys.length - 1),
    description: String(chosen.active_keymap || ""),
    // Every device with the same list moves together, so none is left behind.
    devices: all.filter(function (k) { return k.layout === chosen.layout && k.variant === chosen.variant })
      .map(function (k) { return String(k.name || "") }).filter(function (name) { return name !== "" })
  }
}

function eventKeyboard(data) {
  var name = String(data || "").split(",")[0]
  return UNTYPED.test(name) ? "" : name
}

function normalize(text) {
  return String(text || "").toLowerCase().normalize("NFD").replace(/[̀-ͯ]/g, "")
}

function family(key) { return FAMILIES[key] || "" }

// Catalog entries that match the query and are not installed yet.
function search(catalog, query, installed, limit) {
  var free = catalog.filter(function (item) { return installed.indexOf(item.key) === -1 })
  var words = normalize(query).split(/\s+/).filter(function (w) { return w !== "" })
  if (words.length === 0) {
    return POPULAR.map(function (key) { return free.filter(function (item) { return item.key === key })[0] })
      .filter(function (item) { return !!item }).slice(0, limit)
  }
  var scored = []
  free.forEach(function (item, order) {
    var name = normalize(item.name), haystack = name + " " + normalize(item.key.replace(":", " ")) + " " + normalize(family(item.key))
    if (!words.every(function (w) { return haystack.indexOf(w) !== -1 })) return
    var score = normalize(family(item.key)) === words[0] ? 0 : name.indexOf(words[0]) === 0 ? 1 : 2
    if (POPULAR.indexOf(item.key) !== -1) score -= 0.5
    scored.push({ item: item, score: score, order: order })
  })
  return scored.sort(function (a, b) { return a.score - b.score || a.order - b.order })
    .slice(0, limit).map(function (s) { return s.item })
}

// Number row to layout position. AZERTY types these symbols without Shift.
function digitIndex(text) {
  var plain = "1234".indexOf(text)
  return text.length !== 1 ? -1 : plain !== -1 ? plain : "&é\"'".indexOf(text)
}

function parseQr(text) {
  var lines = String(text || "").trim().split(/\r?\n/)
  if (lines[0].indexOf("meta\t") === 0) lines.shift()
  var size = lines.length
  var valid = size > 20 && lines.every(function (l) { return l.length === size && /^[01]+$/.test(l) })
  return valid ? lines : []
}

function parseList(text) {
  try { var v = JSON.parse(text); return Array.isArray(v) ? v : [] } catch (e) { return [] }
}

function parseObject(text) {
  try { var v = JSON.parse(text); return v && typeof v === "object" && !Array.isArray(v) ? v : {} } catch (e) { return {} }
}

if (typeof module !== "undefined") {
  module.exports = { MAX_LAYOUTS: MAX_LAYOUTS, FAMILIES: FAMILIES, POPULAR: POPULAR, layoutKeys: layoutKeys,
    shortLabel: shortLabel, labels: labels, readKeyboards: readKeyboards, eventKeyboard: eventKeyboard,
    search: search, digitIndex: digitIndex, parseQr: parseQr, parseList: parseList, parseObject: parseObject, family: family }
}
