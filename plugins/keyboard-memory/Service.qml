import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import "Memory.js" as Memory

// Hyprland starts every session on the first layout. This saves the layout at
// each switch, and puts it back at login and when a keyboard is plugged in.
Item {
  id: root

  property string saved: ""
  property var known: []
  property string switched: ""
  property bool readAgain: false

  function read() {
    if (devices.running) { readAgain = true; return }
    readAgain = false
    devices.running = true
  }

  function apply(text) {
    // Read again before acting if a switch came in meanwhile.
    if (readAgain) return
    var next = Memory.decide(text, saved, known, switched)
    if (!next) return
    known = next.known
    switched = ""
    if (next.save !== saved) {
      saved = next.save
      store.setText(saved + "\n")
    }
    if (next.move.length > 0)
      Quickshell.execDetached(["hyprctl", "--batch", next.move.map(function(k) {
        return "switchxkblayout " + k.name + " " + k.index
      }).join(" ; ")])
  }

  FileView {
    id: store
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy-addons/keyboard-layout"
    blockLoading: true
    atomicWrites: true
    printErrors: false
  }

  Process {
    id: devices
    command: ["hyprctl", "-j", "devices"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.apply(text) }
    onExited: if (root.readAgain) root.read()
  }

  // One switch can send an event for each keyboard.
  Timer { id: settle; interval: 200; onTriggered: root.read() }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name !== "activelayout") return
      var name = Memory.eventKeyboard(event.data)
      if (!Memory.isTyped(name)) return
      root.switched = name
      settle.restart()
    }
  }

  // Leaving is noticed too, so the same keyboard counts as new when it returns.
  Connections {
    target: InputDevices
    function onChanged() { if (!settle.running) root.read() }
  }

  Component.onCompleted: {
    saved = String(store.text() || "").trim()
    read()
  }
}
