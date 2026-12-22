.pragma library

// Moving the widget makes the bar rebuild it, which closes its panel. The page
// to reopen is kept here because this library outlives the rebuilt widget.
var pending = null

function requestReopen(page, screen) {
  pending = { page: page, screen: screen, until: Date.now() + 4000 }
}

function takeReopen(screen) {
  if (!pending) return ""
  if (Date.now() > pending.until) { pending = null; return "" }
  if (pending.screen && screen && pending.screen !== screen) return ""
  var page = pending.page
  pending = null
  return page
}
