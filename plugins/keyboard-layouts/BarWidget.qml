import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Keyboard layouts behind one button on the bar.
Panel {
  id: root
  moduleName: "haytam.keyboard-layouts"
  ipcTarget: "haytam.keyboard-layouts"
  manageIpc: false

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.4)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property string helper: decodeURIComponent(String(Qt.resolvedUrl("helper.py")).replace(/^file:\/\//, ""))

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ---- Settings, from this widget's shell.json entry ------------------------
  readonly property string labelStyle: String(setting("label", "both"))
  readonly property string clickAction: String(setting("click", "panel"))
  readonly property bool scrollSwitches: setting("scroll", true) === true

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

  // ---- Keyboard cursor --------------------------------------------------------
  // Up and Down walk the rows. Enter uses the row under the cursor.
  property string cursor: ""
  readonly property var rows: {
    var list = layouts.map(function(key, i) { return "layout:" + i })
    if (!layoutsFull) list.push("search")
    results.forEach(function(item, i) { list.push("result:" + i) })
    return list
  }
  onRowsChanged: if (cursor !== "" && rows.indexOf(cursor) < 0) cursor = rows[rows.length - 1]

  function moveCursor(step) {
    var at = rows.indexOf(cursor)
    cursor = rows[Math.max(0, Math.min(rows.length - 1, at + step))]
    if (cursor === "search" && panel.loadedContent) panel.loadedContent.focusSearch()
  }

  function activate() {
    var parts = cursor.split(":"), index = Number(parts[1])
    if (parts[0] === "layout") switchTo(index)
    else if (parts[0] === "result") addLayout(results[index].key)
    else if (cursor === "search") panel.loadedContent.focusSearch()
  }

  onOpenedChanged: {
    if (opened) {
      cursor = ""
      error = ""
      if (catalog.length === 0 && !catalogProc.running) catalogProc.running = true
      readLayouts()
    } else {
      query = ""
      if (panel.loadedContent) panel.loadedContent.resetSearch()
    }
  }

  ShellIpc {
    target: root.ipcTarget
    function open(): void { root.open() }
    function show(): void { root.open() }
    function close(): void { root.close() }
    function hide(): void { root.close() }
    function toggle(): void { root.opened ? root.close() : root.open() }
    function next(): void { root.nextLayout(1) }
    function previous(): void { root.nextLayout(-1) }
  }

  Component.onCompleted: readLayouts()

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
      else root.open()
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
          root.moveCursor(event.key === Qt.Key_Down ? 1 : -1)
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

      onMoveRequested: function(dx, dy) { if (dy !== 0) root.moveCursor(dy) }
      onActivateRequested: root.activate()
      onCloseRequested: root.close()
      onDeleteRequested: if (root.cursor.indexOf("layout:") === 0) root.removeLayout(Number(root.cursor.split(":")[1]))
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(text) {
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

          KeyboardPage { id: keyboardPage; width: parent.width }
        }
      }
    }
  }
}
