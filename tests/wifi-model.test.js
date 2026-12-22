// Run: node tests/wifi-model.test.js
const assert = require("assert"), M = require("../plugins/wifi-qr/Model.js")
const square = Array(21).fill("01".repeat(10) + "1")
assert.deepStrictEqual(M.parseQr("meta\twlan0\tWPA\tcafe\n" + square.join("\n")), square)
assert.deepStrictEqual(M.parseQr("<b>no</b>"), [])
assert.deepStrictEqual(M.parseList("oops"), [])
assert.deepStrictEqual(M.parseObject("[1]"), {})
console.log("wifi model ok")
