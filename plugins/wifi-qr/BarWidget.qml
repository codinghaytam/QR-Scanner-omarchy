import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Join a Wi-Fi network from a QR code, or show a code for the current one.
Panel {
  id: root
  moduleName: "haytam.wifi-qr"
  ipcTarget: "haytam.wifi-qr"
  manageIpc: false

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.4)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property string scanner: decodeURIComponent(String(Qt.resolvedUrl("wifi-qr")).replace(/^file:\/\//, ""))
  readonly property string clickAction: String(setting("click", "panel"))
  readonly property string cameraDevice: String(setting("camera", ""))

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ---- Wi-Fi -----------------------------------------------------------------
  property var wifi: ({})
  property var nearby: []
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
    running: root.opened
    onTriggered: root.readWifi()
  }
  Timer { id: wifiSettle; interval: 1500; onTriggered: root.readWifi() }

  // ---- Keyboard cursor -------------------------------------------------------
  // Up and Down walk the rows. Left and Right pick a scan button.
  property string cursor: ""
  property int cursorPart: 0
  readonly property var rows: {
    var list = ["wifi", "join"]
    if (online) list.push("share")
    saved.forEach(function(n, i) { list.push("saved:" + i) })
    list.push("all")
    return list
  }
  onRowsChanged: if (cursor !== "" && rows.indexOf(cursor) < 0) cursor = rows[rows.length - 1]

  function moveCursor(dx, dy) {
    if (dy !== 0) {
      cursor = rows[Math.max(0, Math.min(rows.length - 1, rows.indexOf(cursor) + dy))]
      cursorPart = 0
    } else if (cursor === "join") cursorPart = dx > 0 ? 1 : 0
  }

  function activate() {
    if (cursor.indexOf("saved:") === 0) joinSaved(saved[Number(cursor.split(":")[1])].ssid)
    else if (cursor === "wifi") toggleWifi()
    else if (cursor === "join") scan(cursorPart === 1 ? "screen" : "camera")
    else if (cursor === "share") toggleShare()
    else if (cursor === "all") openNetworkPanel()
  }

  onOpenedChanged: {
    cursor = ""
    netError = ""
    // The code holds the Wi-Fi password, so it does not stay in memory.
    qrRows = []
    if (opened) readWifi()
  }

  ShellIpc {
    target: root.ipcTarget
    function open(): void { root.open() }
    function show(): void { root.open() }
    function close(): void { root.close() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function share(): void { root.open(); root.shareWhenOnline = true }
    function scan(): void { root.scan("camera") }
  }

  // ---- Bar button ------------------------------------------------------------
  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰐲"
    horizontalMargin: 6
    tooltipText: strings.t("tooltip")
    onPressed: function(mouseButton) {
      if ((root.clickAction === "scan") === (mouseButton === Qt.LeftButton)) root.scan("camera")
      else root.toggle()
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
      anchors.fill: parent
      implicitHeight: body.implicitHeight

      function reveal(item) {
        var top = item.mapToItem(body, 0, 0).y, bottom = top + item.height
        var max = Math.max(0, flick.contentHeight - flick.height)
        if (top < flick.contentY) flick.contentY = Math.max(0, top - Style.space(8))
        else if (bottom > flick.contentY + flick.height) flick.contentY = Math.min(max, bottom - flick.height + Style.space(8))
      }

      onMoveRequested: function(dx, dy) { root.moveCursor(dx, dy) }
      onActivateRequested: root.activate()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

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
      }
    }
  }
}
