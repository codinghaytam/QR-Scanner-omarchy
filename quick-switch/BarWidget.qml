import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// The current keyboard layout. Click or scroll to switch.
BarWidget {
  id: root
  moduleName: "haytam.quick-switch"

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ---- Settings, from this widget's shell.json entry ------------------------
  readonly property string labelStyle: String(setting("label", "both"))
  readonly property bool scrollSwitches: setting("scroll", true) === true

  // ---- Keyboard layouts ------------------------------------------------------
  property var layouts: []
  property int layoutIndex: 0
  property string layoutName: ""
  property var devices: []
  property string typedKeyboard: ""
  readonly property var codes: Model.labels(layouts)

  property bool readAgain: false
  function readLayouts() {
    if (devicesProc.running) { readAgain = true; return }
    readAgain = false
    devicesProc.running = true
  }

  function switchTo(index) {
    if (index < 0 || index >= layouts.length || devices.length === 0) return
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

  ShellIpc {
    target: root.moduleName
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
    onPressed: function(mouseButton) { root.nextLayout(mouseButton === Qt.RightButton ? -1 : 1) }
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
}
