import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model
import "Store.js" as Store

// Keyboard layouts, Wi-Fi QR codes, and the settings for both, behind one
// button on the bar.
Panel {
  id: root
  moduleName: "haytam.quick-switch"
  ipcTarget: "haytam.quick-switch"
  manageIpc: false

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.4)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property string helper: decodeURIComponent(String(Qt.resolvedUrl("helper.py")).replace(/^file:\/\//, ""))
  readonly property string scanner: Quickshell.env("HOME") + "/.local/bin/wifi-qr"
  readonly property string screenName: {
    var window = root.QsWindow.window
    return window && window.screen ? String(window.screen.name) : ""
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ---- Settings, kept in this widget's shell.json entry ----------------------
  // `changed` shows a choice at once, before shell.json comes back with it.
  property var changed: ({})
  onSettingsChanged: Qt.callLater(function() { root.changed = ({}) })

  function option(name, fallback) {
    return changed[name] !== undefined ? changed[name] : setting(name, fallback)
  }

  function setOption(name, value) {
    var next = Object.assign({}, changed)
    next[name] = value
    changed = next
    Quickshell.execDetached(["omarchy-bar", "set", moduleName, name, JSON.stringify(value), "--json"])
  }

  readonly property string labelStyle: String(option("label", "both"))
  readonly property string clickAction: String(option("click", "panel"))
  readonly property bool scrollSwitches: option("scroll", true) === true
  readonly property string startPage: String(option("page", "keyboard"))
  readonly property string cameraDevice: String(option("camera", ""))

  // ---- Bar position ----------------------------------------------------------
  readonly property string section: {
    var layout = barFile.config.bar && barFile.config.bar.layout ? barFile.config.bar.layout : {}
    for (var name in layout) {
      var entries = Array.isArray(layout[name]) ? layout[name] : []
      if (entries.some(function(e) { return e && (e.id || e) === root.moduleName })) return name
    }
    return ""
  }
  readonly property bool builtinShown: JSON.stringify(barFile.config).indexOf('"omarchy.keyboard-layout"') !== -1

  FileView {
    id: barFile
    property var config: ({})
    path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy/shell.json"
    watchChanges: true
    printErrors: false
    onLoaded: config = Model.parseObject(text())
    onFileChanged: reload()
  }

  function moveTo(target) {
    if (target === section) return
    Store.requestReopen("settings", screenName)
    var args = ["omarchy-bar", "move", moduleName, "--section", target]
    // Start on the clock's side of the section.
    if (target === "centerEnd" || target === "right") args = args.concat(["--index", "0"])
    Quickshell.execDetached(args)
  }

  function nudge(step) {
    Store.requestReopen("settings", screenName)
    Quickshell.execDetached(["/usr/bin/python3", helper, "nudge", moduleName, String(step)])
  }

  function toggleBuiltin() {
    Store.requestReopen("settings", screenName)
    Quickshell.execDetached(builtinShown
      ? ["omarchy-plugin-disable", "omarchy.keyboard-layout"]
      : ["omarchy-bar", "put", "omarchy.keyboard-layout", "--after", moduleName])
  }

  // ---- Keyboard layouts ------------------------------------------------------
  property var layouts: []
  property int layoutIndex: 0
  property string layoutName: ""
  property var devices: []
  property string typedKeyboard: ""
  property var catalog: []
  property string query: ""
  property string error: ""
  readonly property bool saving: saveProc.running
  readonly property var codes: Model.labels(layouts)
  readonly property bool layoutsFull: layouts.length >= Model.MAX_LAYOUTS
  readonly property var results: layoutsFull ? [] : Model.search(catalog, query, layouts, 6)

  function nameOf(key) {
    for (var i = 0; i < catalog.length; i++) if (catalog[i].key === key) return catalog[i].name
    return key === layouts[layoutIndex] && layoutName !== "" ? layoutName : key
  }

  property bool readAgain: false
  function readLayouts() {
    if (devicesProc.running) { readAgain = true; return }
    readAgain = false
    devicesProc.running = true
  }

  function switchTo(index) {
    if (saving || index < 0 || index >= layouts.length || devices.length === 0) return
    layoutIndex = index
    layoutName = ""
    // One position for every keyboard keeps them on the same layout.
    Quickshell.execDetached(["hyprctl", "--batch",
      devices.map(function(name) { return "switchxkblayout " + name + " " + index }).join(" ; ")])
    settle.restart()
  }

  function nextLayout(step) {
    if (layouts.length > 1) switchTo((layoutIndex + step + layouts.length) % layouts.length)
  }

  function saveLayouts(keys) {
    if (saving || keys.length === 0 || keys.length > Model.MAX_LAYOUTS) return
    error = ""
    saveProc.command = ["/usr/bin/python3", helper, "save", layouts[layoutIndex] || keys[0]].concat(keys)
    saveProc.running = true
  }

  function addLayout(key) {
    if (saving || layoutsFull || layouts.indexOf(key) !== -1) return
    saveLayouts(layouts.concat([key]))
    query = ""
    if (panel.loadedContent) panel.loadedContent.resetSearch()
  }

  function removeLayout(index) {
    if (layouts.length > 1) saveLayouts(layouts.filter(function(key, i) { return i !== index }))
  }

  function raiseLayout(index) {
    if (index < 1) return
    var keys = layouts.slice()
    keys.splice(index - 1, 0, keys.splice(index, 1)[0])
    saveLayouts(keys)
  }

  Process {
    id: devicesProc
    command: ["hyprctl", "-j", "devices"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var reading = Model.readKeyboards(text, root.typedKeyboard)
        if (!reading) return
        // An unchanged list keeps its value, so its rows are not rebuilt.
        if (reading.keys.join() !== root.layouts.join()) root.layouts = reading.keys
        root.layoutIndex = reading.index
        root.layoutName = reading.description
        root.devices = reading.devices
      }
    }
    onExited: if (root.readAgain) root.readLayouts()
  }

  Process {
    id: catalogProc
    command: ["/usr/bin/python3", root.helper, "catalog"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.catalog = Model.parseList(text) }
  }

  Process {
    id: saveProc
    stderr: StdioCollector { id: saveError; waitForEnd: true }
    onExited: function(code) {
      if (code !== 0) root.error = String(saveError.text || "").trim().split("\n").pop()
      root.readLayouts()
    }
  }

  Timer { id: settle; interval: 300; onTriggered: root.readLayouts() }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name === "activelayout") {
        var name = Model.eventKeyboard(event.data)
        if (name) root.typedKeyboard = name
        settle.restart()
      } else if (event.name === "configreloaded") settle.restart()
    }
  }

  Connections {
    target: InputDevices
    function onChanged() { root.readLayouts() }
  }

  // ---- Wi-Fi -----------------------------------------------------------------
  property var wifi: ({})
  property var nearby: []
  property var cameras: []
  property var qrRows: []
  property string joining: ""
  property string netError: ""
  readonly property bool wifiOn: wifi.radio === "on"
  readonly property bool online: wifi.connected === true
  readonly property var saved: nearby.filter(function(n) { return n.known && !n.connected }).slice(0, 5)

  function readWifi() {
    if (!statusProc.running) statusProc.running = true
    if (!nearbyProc.running) nearbyProc.running = true
  }

  function toggleWifi() {
    qrRows = []
    wifi = Object.assign({}, wifi, { radio: wifiOn ? "off" : "on", connected: false })
    Quickshell.execDetached(["omarchy-network-wifi", wifiOn ? "on" : "off"])
    wifiSettle.restart()
  }

  function scan(source) {
    // The scanner needs the screen, and it has to outlive this panel.
    if (source === "screen") Quickshell.execDetached([scanner, "--screen"])
    else Quickshell.execDetached(cameraDevice ? [scanner, cameraDevice] : [scanner])
    close()
  }

  function toggleShare() {
    netError = ""
    if (qrRows.length > 0) { qrRows = []; return }
    if (online && !qrProc.running) qrProc.running = true
  }

  // Set by the share command, which can run before the Wi-Fi state is known.
  property bool shareWhenOnline: false
  onWifiChanged: if (shareWhenOnline) Qt.callLater(function() {
    // Deferred, so `online` has followed the new state.
    root.shareWhenOnline = false
    if (root.online && root.opened && root.qrRows.length === 0) root.toggleShare()
  })

  function joinSaved(ssid) {
    if (joinProc.running) return
    netError = ""
    qrRows = []
    joining = ssid
    joinProc.command = ["omarchy-network-wifi", "connect", "--", ssid]
    joinProc.running = true
  }

  function openNetworkPanel() {
    close()
    Quickshell.execDetached(["omarchy-shell", "omarchy.network", "open"])
  }

  Process {
    id: statusProc
    command: ["omarchy-network-wifi", "status", "--json"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.wifi = Model.parseObject(text) }
  }

  Process {
    id: nearbyProc
    command: ["omarchy-network-wifi", "list", "--json"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.nearby = Model.parseList(text) }
  }

  Process {
    id: cameraProc
    command: [root.scanner, "--cameras"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.cameras = Model.parseList(text) }
  }

  Process {
    id: qrProc
    command: ["omarchy-network-qr", "--meta"]
    stdout: StdioCollector {
      waitForEnd: true
      // A code that arrives after the panel closed is dropped.
      onStreamFinished: root.qrRows = root.opened ? Model.parseQr(text) : []
    }
    onExited: function(code) { if (code !== 0) root.netError = strings.t("net.qrFailed") }
  }

  Process {
    id: joinProc
    onExited: function(code) {
      if (code !== 0) root.netError = strings.t("net.connectFailed").arg(root.joining)
      root.joining = ""
      root.readWifi()
    }
  }

  // Wi-Fi state is only read while its page is on show.
  Timer {
    interval: 5000
    repeat: true
    running: root.opened && root.page === "connect"
    onTriggered: root.readWifi()
  }
  Timer { id: wifiSettle; interval: 1500; onTriggered: root.readWifi() }

  // ---- Pages and keyboard cursor ---------------------------------------------
  // Up and Down walk the rows. Left and Right change the row under the cursor.
  readonly property var pages: ["keyboard", "connect", "settings"]
  property string page: "keyboard"
  property string cursor: ""
  property int cursorPart: 0
  readonly property var rows: {
    var list = ["tabs"]
    if (page === "keyboard") {
      layouts.forEach(function(key, i) { list.push("layout:" + i) })
      if (!layoutsFull) list.push("search")
      results.forEach(function(item, i) { list.push("result:" + i) })
    } else if (page === "connect") {
      list.push("wifi", "join")
      if (online) list.push("share")
      saved.forEach(function(n, i) { list.push("saved:" + i) })
      list.push("all")
    } else {
      list.push("position", "order", "label", "click", "page", "scroll", "builtin")
      if (cameras.length > 1) list.push("camera")
    }
    return list
  }
  onRowsChanged: if (cursor !== "" && rows.indexOf(cursor) < 0) cursor = rows[rows.length - 1]

  readonly property var choices: ({
    position: [
      { value: "left", label: strings.t("set.left") },
      { value: "centerBegin", label: strings.t("set.beforeClock") },
      { value: "centerEnd", label: strings.t("set.afterClock") },
      { value: "right", label: strings.t("set.right") }
    ],
    label: [
      { value: "code", label: strings.t("set.code") },
      { value: "icon", label: strings.t("set.icon") },
      { value: "both", label: strings.t("set.both") }
    ],
    click: [
      { value: "panel", label: strings.t("set.openPanel") },
      { value: "next", label: strings.t("set.nextLayout") }
    ],
    page: [
      { value: "keyboard", label: strings.t("tab.keyboard") },
      { value: "connect", label: strings.t("tab.connect") }
    ],
    camera: cameras
  })

  function choiceValue(name) {
    if (name === "position") return section
    if (name === "label") return labelStyle
    if (name === "click") return clickAction
    if (name === "page") return startPage
    return cameraDevice || (cameras.length > 0 ? cameras[0].value : "")
  }

  function choose(name, value) {
    if (name === "position") moveTo(value)
    else if (choiceValue(name) !== value) setOption(name, value)
  }

  function showPage(name) {
    if (pages.indexOf(name) < 0) return
    page = name
    qrRows = []
    netError = ""
    error = ""
    if (name === "connect") readWifi()
    if (name === "settings" && !cameraProc.running) cameraProc.running = true
  }

  function openPage(name) {
    showPage(pages.indexOf(name) >= 0 ? name : startPage)
    open()
  }

  function moveCursor(dx, dy) {
    if (cursor === "") { cursor = "tabs"; if (dy <= 0 && dx === 0) return }
    if (dy !== 0) {
      cursor = rows[Math.max(0, Math.min(rows.length - 1, rows.indexOf(cursor) + dy))]
      cursorPart = 0
      if (cursor === "search" && panel.loadedContent) panel.loadedContent.focusSearch()
      return
    }
    if (cursor === "tabs") showPage(pages[Math.max(0, Math.min(pages.length - 1, pages.indexOf(page) + dx))])
    else if (cursor === "join") cursorPart = dx > 0 ? 1 : 0
    else if (cursor === "order") nudge(dx)
    else if (choices[cursor]) {
      var list = choices[cursor], at = 0
      for (var i = 0; i < list.length; i++) if (list[i].value === choiceValue(cursor)) at = i
      choose(cursor, list[Math.max(0, Math.min(list.length - 1, at + dx))].value)
    }
  }

  function activate() {
    var parts = cursor.split(":"), index = Number(parts[1])
    if (parts[0] === "layout") switchTo(index)
    else if (parts[0] === "result") addLayout(results[index].key)
    else if (parts[0] === "saved") joinSaved(saved[index].ssid)
    else if (cursor === "search") panel.loadedContent.focusSearch()
    else if (cursor === "wifi") toggleWifi()
    else if (cursor === "join") scan(cursorPart === 1 ? "screen" : "camera")
    else if (cursor === "share") toggleShare()
    else if (cursor === "all") openNetworkPanel()
    else if (cursor === "scroll") setOption("scroll", !scrollSwitches)
    else if (cursor === "builtin") toggleBuiltin()
  }

  onOpenedChanged: {
    if (opened) {
      cursor = ""
      if (catalog.length === 0 && !catalogProc.running) catalogProc.running = true
      readLayouts()
    } else {
      // The code holds the Wi-Fi password, so it does not stay in memory.
      qrRows = []
      query = ""
      if (panel.loadedContent) panel.loadedContent.resetSearch()
    }
  }

  ShellIpc {
    target: root.ipcTarget
    function open(): void { root.openPage("") }
    function show(): void { root.openPage("") }
    function close(): void { root.close() }
    function hide(): void { root.close() }
    function toggle(): void { root.opened ? root.close() : root.openPage("") }
    function page(name: string): void { root.openPage(name) }
    function share(): void { root.openPage("connect"); root.shareWhenOnline = true }
    function next(): void { root.nextLayout(1) }
    function previous(): void { root.nextLayout(-1) }
  }

  Timer {
    id: reopen
    interval: 150
    onTriggered: { var name = Store.takeReopen(root.screenName); if (name) root.openPage(name) }
  }

  Component.onCompleted: { readLayouts(); reopen.start() }

  // ---- Bar button ------------------------------------------------------------
  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    readonly property string code: root.codes[root.layoutIndex] || ""
    text: root.labelStyle === "icon" || code === "" ? "󰌌"
      : root.labelStyle === "code" ? code
      : button.vertical ? "󰌌\n" + code : "󰌌 " + code
    fontSize: root.labelStyle === "icon" || code === "" ? Style.font.body : Style.font.caption
    horizontalMargin: 6
    tooltipText: strings.t("tooltip.layout").arg(root.layoutName)
    onPressed: function(mouseButton) {
      var cycles = (root.clickAction === "next") === (mouseButton === Qt.LeftButton)
      if (cycles) root.nextLayout(1)
      else if (root.opened) root.close()
      else root.openPage("")
    }
    // A touchpad sends many small steps. 120 is one notch of a mouse wheel.
    property int scrolled: 0
    onWheelMoved: function(delta) {
      if (!root.scrollSwitches) return
      scrolled += delta
      if (Math.abs(scrolled) < 120) return
      root.nextLayout(scrolled > 0 ? -1 : 1)
      scrolled = 0
    }
  }

  // ---- Panel parts -----------------------------------------------------------
  component Txt: Text {
    textFormat: Text.PlainText
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  component Note: Txt {
    width: parent ? parent.width : 0
    leftPadding: Style.space(6)
    rightPadding: Style.space(6)
    color: root.dim
    font.pixelSize: Style.font.caption
    wrapMode: Text.WordWrap
    elide: Text.ElideNone
  }

  component Section: PanelSectionHeader {
    foreground: root.foreground
    fontFamily: root.fontFamily
    bottomPadding: Style.space(2)
  }

  component Btn: Button {
    foreground: root.foreground
    accent: root.accent
    fontFamily: root.fontFamily
    bordered: true
  }

  component RowSurface: CursorSurface {
    id: surface
    property string rowKey: ""
    signal activated()
    width: parent ? parent.width : 0
    implicitHeight: Style.space(32)
    foreground: root.foreground
    accent: root.accent
    hasCursor: root.cursor === rowKey
    onHasCursorChanged: if (hasCursor && panel.loadedContent) panel.loadedContent.reveal(surface)
    HoverHandler { onHoveredChanged: if (hovered) root.cursor = surface.rowKey }
    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: surface.activated() }
  }

  component Segments: Row {
    id: segments
    property string rowKey: ""
    property var options: []
    property string value: ""
    signal picked(string value)
    width: parent ? parent.width : 0
    spacing: Style.spacing.sm
    Repeater {
      model: segments.options
      delegate: Btn {
        required property var modelData
        required property int index
        width: (segments.width - segments.spacing * (segments.options.length - 1)) / segments.options.length
        horizontalPadding: Style.space(4)
        text: modelData.label
        fontSize: Style.font.bodySmall
        selected: modelData.value === segments.value
        hasCursor: root.cursor === segments.rowKey && selected
        onClicked: segments.picked(modelData.value)
        onHovered: function(on) { if (on) root.cursor = segments.rowKey }
      }
    }
  }

  component ChoiceRow: Column {
    id: choice
    property string name: ""
    property string title: ""
    width: parent ? parent.width : 0
    spacing: Style.space(4)
    Txt { text: choice.title; color: root.dim; font.pixelSize: Style.font.bodySmall; visible: text !== "" }
    Segments {
      rowKey: choice.name
      options: root.choices[choice.name]
      value: root.choiceValue(choice.name)
      onPicked: function(v) { root.choose(choice.name, v) }
    }
  }

  component SwitchRow: RowSurface {
    id: switchRow
    property string label: ""
    property bool checked: false
    Txt {
      anchors.left: parent.left
      anchors.leftMargin: Style.space(6)
      anchors.right: toggle.left
      anchors.verticalCenter: parent.verticalCenter
      text: switchRow.label
    }
    ToggleSwitch {
      id: toggle
      anchors.right: parent.right
      anchors.rightMargin: Style.space(6)
      anchors.verticalCenter: parent.verticalCenter
      checked: switchRow.checked
      interactive: false
      trackHeight: Style.space(20)
      foreground: root.foreground
      accent: root.accent
    }
  }

  // ---- Keyboard page ---------------------------------------------------------
  component KeyboardPage: Column {
    property alias search: searchField
    spacing: Style.space(4)

    Section { text: strings.t("kb.installed") }

    Repeater {
      model: root.layouts
      delegate: RowSurface {
        id: layoutRow
        required property string modelData
        required property int index
        readonly property bool active: index === root.layoutIndex
        rowKey: "layout:" + index
        implicitHeight: Style.space(38)
        current: active
        opacity: root.saving ? 0.5 : 1
        onActivated: root.switchTo(index)

        Rectangle {
          id: badge
          anchors.left: parent.left
          anchors.leftMargin: Style.space(6)
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(44)
          height: Style.space(24)
          radius: Style.cornerRadius
          color: layoutRow.active ? root.accent : Util.alpha(root.foreground, 0.1)
          Txt {
            anchors.centerIn: parent
            text: root.codes[layoutRow.index] || ""
            color: layoutRow.active ? Commons.Color.background : root.foreground
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }
        }
        Txt {
          anchors.left: badge.right
          anchors.leftMargin: Style.space(10)
          anchors.right: actions.left
          anchors.verticalCenter: parent.verticalCenter
          text: root.nameOf(layoutRow.modelData)
          font.bold: layoutRow.active
        }
        Row {
          id: actions
          anchors.right: parent.right
          anchors.rightMargin: Style.space(6)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(4)
          visible: root.layouts.length > 1
          PanelActionButton {
            iconText: "󰁝"
            visible: layoutRow.index > 0
            enabled: !root.saving
            tooltipText: strings.t("kb.moveUp")
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: root.raiseLayout(layoutRow.index)
          }
          PanelActionButton {
            iconText: "󰅖"
            enabled: !root.saving
            tooltipText: strings.t("kb.remove")
            foreground: root.foreground
            hoverColor: root.urgent
            fontFamily: root.fontFamily
            onClicked: root.removeLayout(layoutRow.index)
          }
        }
      }
    }

    Note { visible: root.layouts.length > 1; text: strings.t("kb.shortcuts") }
    Note { visible: root.error !== ""; text: root.error; color: root.urgent }
    Note { visible: root.saving; text: strings.t("kb.working") }

    Item { width: 1; height: Style.space(4) }
    Section { text: strings.t("kb.add") }
    Note { visible: root.layoutsFull; text: strings.t("kb.full").arg(Commons.I18n.formatNumber(Model.MAX_LAYOUTS)) }

    TextField {
      id: searchField
      visible: !root.layoutsFull
      width: parent.width
      placeholderText: strings.t("kb.search")
      foreground: root.foreground
      accent: root.accent
      hasCursor: root.cursor === "search"
      onTextChanged: root.query = text
      onActiveFocusChanged: if (activeFocus) root.cursor = "search"
      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape && text !== "") text = ""
        else if (event.key === Qt.Key_Escape) root.close()
        else if (event.key === Qt.Key_Down || event.key === Qt.Key_Up) {
          panel.loadedContent.forceActiveFocus()
          root.moveCursor(0, event.key === Qt.Key_Down ? 1 : -1)
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          if (text !== "" && root.results.length > 0) root.addLayout(root.results[0].key)
        } else return
        event.accepted = true
      }
    }

    Repeater {
      model: root.results
      delegate: RowSurface {
        id: resultRow
        required property var modelData
        required property int index
        rowKey: "result:" + index
        implicitHeight: Style.space(28)
        onActivated: root.addLayout(modelData.key)
        Txt {
          anchors.left: parent.left
          anchors.leftMargin: Style.space(6)
          anchors.right: tag.left
          anchors.rightMargin: Style.space(6)
          anchors.verticalCenter: parent.verticalCenter
          text: "󰐕  " + resultRow.modelData.name
        }
        Txt {
          id: tag
          anchors.right: parent.right
          anchors.rightMargin: Style.space(6)
          anchors.verticalCenter: parent.verticalCenter
          text: Model.family(resultRow.modelData.key)
          color: root.dim
          font.pixelSize: Style.font.caption
        }
      }
    }
    Note { visible: !root.layoutsFull && root.catalog.length > 0 && root.results.length === 0; text: strings.t("kb.none") }
  }

  // ---- Connect page ----------------------------------------------------------
  component ConnectPage: Column {
    spacing: Style.space(6)

    RowSurface {
      rowKey: "wifi"
      implicitHeight: Style.space(46)
      onActivated: root.toggleWifi()
      Txt {
        id: wifiIcon
        anchors.left: parent.left
        anchors.leftMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        text: root.wifiOn ? "󰖩" : "󰖪"
        color: root.online ? root.accent : root.dim
        font.pixelSize: Style.font.title
      }
      Column {
        anchors.left: wifiIcon.right
        anchors.leftMargin: Style.space(12)
        anchors.right: wifiSwitch.left
        anchors.rightMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        Txt {
          width: parent.width
          text: root.joining !== "" ? strings.t("net.connecting") : root.online ? String(root.wifi.ssid || "")
            : root.wifiOn ? strings.t("net.disconnected") : strings.t("net.off")
          font.bold: true
        }
        Txt {
          width: parent.width
          visible: root.online && root.joining === ""
          text: strings.t("net.signal").arg(Commons.I18n.formatNumber(Number(root.wifi.signal) || 0)) + " · " + String(root.wifi.ip || "")
          color: root.dim
          font.pixelSize: Style.font.caption
        }
      }
      ToggleSwitch {
        id: wifiSwitch
        anchors.right: parent.right
        anchors.rightMargin: Style.space(6)
        anchors.verticalCenter: parent.verticalCenter
        checked: root.wifiOn
        interactive: false
        trackHeight: Style.space(20)
        foreground: root.foreground
        accent: root.accent
      }
    }
    Note { visible: root.netError !== ""; text: root.netError; color: root.urgent }

    Section { text: strings.t("net.join") }
    Row {
      width: parent.width
      spacing: Style.spacing.sm
      Repeater {
        model: [{ source: "camera", icon: "󰄀" }, { source: "screen", icon: "󰹑" }]
        delegate: Btn {
          required property var modelData
          required property int index
          width: (parent.width - parent.spacing) / 2
          enabled: root.wifiOn
          opacity: enabled ? 1 : 0.5
          iconText: modelData.icon
          text: strings.t("net." + modelData.source)
          hasCursor: root.cursor === "join" && root.cursorPart === index
          onClicked: root.scan(modelData.source)
          onHovered: function(on) { if (on) { root.cursor = "join"; root.cursorPart = index } }
        }
      }
    }

    Section { visible: root.online; text: strings.t("net.shareTitle") }
    Btn {
      visible: root.online
      width: parent.width
      iconText: "󰐲"
      text: root.qrRows.length > 0 ? strings.t("net.hide") : strings.t("net.share")
      hasCursor: root.cursor === "share"
      onClicked: root.toggleShare()
      onHovered: function(on) { if (on) root.cursor = "share" }
    }
    Rectangle {
      id: qrCard
      readonly property int modules: root.qrRows.length
      readonly property int cell: modules > 0 ? Math.max(3, Math.floor(Style.space(210) / modules)) : 0
      visible: modules > 0
      anchors.horizontalCenter: parent.horizontalCenter
      width: modules * cell
      height: width
      color: "white"
      Canvas {
        id: qrCanvas
        anchors.fill: parent
        antialiasing: false
        onPaint: {
          var ctx = getContext("2d")
          ctx.reset()
          ctx.fillStyle = "#111111"
          for (var y = 0; y < qrCard.modules; y++)
            for (var x = 0; x < qrCard.modules; x++)
              if (root.qrRows[y].charAt(x) === "1") ctx.fillRect(x * qrCard.cell, y * qrCard.cell, qrCard.cell, qrCard.cell)
        }
        Connections { target: root; function onQrRowsChanged() { qrCanvas.requestPaint() } }
      }
    }
    Note { visible: qrCard.visible; text: strings.t("net.shareHint"); horizontalAlignment: Text.AlignHCenter }

    Section { text: strings.t("net.saved") }
    Note { visible: root.saved.length === 0; text: strings.t("net.noneSaved") }
    Repeater {
      model: root.saved
      delegate: RowSurface {
        id: savedRow
        required property var modelData
        required property int index
        rowKey: "saved:" + index
        opacity: root.joining === "" || root.joining === modelData.ssid ? 1 : 0.5
        onActivated: root.joinSaved(modelData.ssid)
        Txt {
          anchors.left: parent.left
          anchors.leftMargin: Style.space(8)
          anchors.right: strength.left
          anchors.verticalCenter: parent.verticalCenter
          text: "󰖩  " + savedRow.modelData.ssid
        }
        Txt {
          id: strength
          anchors.right: parent.right
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          text: Commons.I18n.formatNumber(Number(savedRow.modelData.signal) || 0) + "%"
          color: root.dim
          font.pixelSize: Style.font.caption
        }
      }
    }
    Btn {
      width: parent.width
      text: strings.t("net.all")
      hasCursor: root.cursor === "all"
      onClicked: root.openNetworkPanel()
      onHovered: function(on) { if (on) root.cursor = "all" }
    }
  }

  // ---- Settings page ---------------------------------------------------------
  component SettingsPage: Column {
    spacing: Style.space(8)

    Section { text: strings.t("set.position") }
    ChoiceRow { name: "position" }
    RowSurface {
      rowKey: "order"
      onActivated: {}
      Txt {
        anchors.left: parent.left
        anchors.leftMargin: Style.space(6)
        anchors.verticalCenter: parent.verticalCenter
        text: strings.t("set.order")
      }
      Row {
        anchors.right: parent.right
        anchors.rightMargin: Style.space(6)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(6)
        Repeater {
          model: [{ icon: "󰁍", step: -1 }, { icon: "󰁔", step: 1 }]
          delegate: PanelActionButton {
            required property var modelData
            iconText: modelData.icon
            foreground: root.foreground
            fontFamily: root.fontFamily
            bordered: true
            onClicked: root.nudge(modelData.step)
          }
        }
      }
    }

    PanelSeparator { foreground: root.foreground }
    Section { text: strings.t("set.look") }
    ChoiceRow { name: "label"; title: strings.t("set.label") }
    ChoiceRow { name: "click"; title: strings.t("set.click") }
    ChoiceRow { name: "page"; title: strings.t("set.page") }
    SwitchRow { rowKey: "scroll"; label: strings.t("set.scroll"); checked: root.scrollSwitches; onActivated: root.setOption("scroll", !root.scrollSwitches) }
    SwitchRow { rowKey: "builtin"; label: strings.t("set.builtin"); checked: root.builtinShown; onActivated: root.toggleBuiltin() }
    ChoiceRow { visible: root.cameras.length > 1; name: "camera"; title: strings.t("set.camera") }
  }

  // ---- Panel -----------------------------------------------------------------
  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(400))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(700))

    content: PanelKeyCatcher {
      id: catcher
      anchors.fill: parent
      implicitHeight: body.implicitHeight
      blocked: keyboardPage.search.activeFocus

      function focusSearch() { keyboardPage.search.forceActiveFocus() }
      function resetSearch() {
        var typing = keyboardPage.search.activeFocus
        keyboardPage.search.text = ""
        if (typing) catcher.forceActiveFocus()
      }
      function reveal(item) {
        var top = item.mapToItem(body, 0, 0).y, bottom = top + item.height
        var max = Math.max(0, flick.contentHeight - flick.height)
        if (top < flick.contentY) flick.contentY = Math.max(0, top - Style.space(8))
        else if (bottom > flick.contentY + flick.height) flick.contentY = Math.min(max, bottom - flick.height + Style.space(8))
      }

      onMoveRequested: function(dx, dy) { root.moveCursor(dx, dy) }
      onActivateRequested: root.activate()
      onCloseRequested: root.close()
      onDeleteRequested: if (root.cursor.indexOf("layout:") === 0) root.removeLayout(Number(root.cursor.split(":")[1]))
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(text) {
        if (root.page !== "keyboard") return
        if (text === "/") focusSearch()
        else root.switchTo(Model.digitIndex(text))
      }

      Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: body.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: flick.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }

        Column {
          id: body
          width: flick.width
          spacing: Style.space(12)

          Segments {
            rowKey: "tabs"
            options: root.pages.map(function(name) { return { value: name, label: strings.t("tab." + name) } })
            value: root.page
            onPicked: function(v) { root.showPage(v) }
          }
          KeyboardPage { id: keyboardPage; width: parent.width; visible: root.page === "keyboard" }
          ConnectPage { width: parent.width; visible: root.page === "connect" }
          SettingsPage { width: parent.width; visible: root.page === "settings" }
        }
      }
    }
  }
}
