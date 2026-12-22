// Reads what the network commands print. It uses no Qt so node can test it.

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
  module.exports = { parseQr: parseQr, parseList: parseList, parseObject: parseObject }
}
