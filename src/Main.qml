import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// One small card that looks and works like Omarchy's emoji picker: type to
// search, arrows to select, Enter to open.
ApplicationWindow {
    id: win
    width: 480
    height: 600
    // A window that can't be resized floats in Hyprland instead of tiling.
    minimumWidth: width
    maximumWidth: width
    minimumHeight: height
    maximumHeight: height
    visible: true
    title: "Omarchy Add-ons"
    color: theme.background
    font.family: "monospace"
    font.pixelSize: 13
    palette.windowText: theme.foreground
    palette.text: theme.foreground

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft

    // What the card shows: list, details, add, remove or help.
    property string view: "list"
    onViewChanged: {
        if (view === "list")
            search.forceActiveFocus()
        else if (view === "add")
            source.forceActiveFocus()
        else
            page.forceActiveFocus()
    }
    function back() {
        if (view === "remove")
            view = "details"
        else if (view !== "list")
            view = "list"
        else if (search.text !== "")
            search.clear()
        else
            close()
    }

    property string selectedId: ""
    readonly property var shown: {
        const words = search.text.toLowerCase().split(/\s+/).filter(word => word)
        return backend.plugins.filter(plugin => {
            const text = `${plugin.name} ${plugin.description} ${plugin.id}`.toLowerCase()
            return words.every(word => text.includes(word))
        })
    }
    readonly property int selectedIndex: shown.findIndex(plugin => plugin.id === selectedId)
    readonly property var selected: shown[selectedIndex] || null
    onShownChanged: if (selectedIndex < 0) {
        if (view === "details" || view === "remove")
            view = "list"
        if (shown.length > 0)
            select(shown[0].id)
    }

    readonly property var sectionNames: ({
        left: qsTr("Left"),
        centerBegin: qsTr("Before the clock"),
        center: qsTr("Center"),
        centerEnd: qsTr("After the clock"),
        right: qsTr("Right"),
        tray: qsTr("Tray")
    })
    function stateOf(plugin) {
        if (!plugin.enabled)
            return qsTr("Off")
        return plugin.widget ? sectionNames[plugin.section] || plugin.section : qsTr("On")
    }

    property string formId: ""
    function select(id) {
        // Emptying the form first gives each plugin its own fields.
        formId = ""
        selectedId = id
        formId = id
        list.positionViewAtIndex(selectedIndex, ListView.Contain)
    }
    function step(by) {
        const next = Math.max(0, Math.min(shown.length - 1, selectedIndex + by))
        if (shown[next])
            select(shown[next].id)
    }
    function toggle(plugin) {
        if (plugin && (plugin.canDisable || !plugin.enabled))
            backend.setEnabled(plugin.id, !plugin.enabled)
    }

    readonly property bool typing: activeFocusItem !== null && activeFocusItem.cursorRectangle !== undefined

    Shortcut { sequence: "Up"; enabled: win.view === "list"; onActivated: win.step(-1) }
    Shortcut { sequence: "Down"; enabled: win.view === "list"; onActivated: win.step(1) }
    Shortcut { sequence: "Return"; enabled: win.view === "list" && win.selected !== null; onActivated: win.view = "details" }
    Shortcut { sequence: "Space"; enabled: win.view === "details" && page.activeFocus && win.activeFocusItem === page; onActivated: win.toggle(win.selected) }
    Shortcut { sequence: "Shift+Left"; enabled: win.view === "details" && !win.typing; onActivated: backend.nudge(win.selectedId, -1) }
    Shortcut { sequence: "Shift+Right"; enabled: win.view === "details" && !win.typing; onActivated: backend.nudge(win.selectedId, 1) }
    Shortcut { sequence: "Delete"; enabled: win.view === "details" && !win.typing && win.selected !== null && win.selected.installed; onActivated: win.view = "remove" }
    Shortcut { sequence: "Escape"; onActivated: win.back() }
    Shortcut { sequence: "Ctrl+N"; onActivated: win.view = "add" }
    Shortcut { sequence: "F1"; onActivated: win.view = win.view === "help" ? "list" : "help" }
    Shortcut { sequence: "F5"; onActivated: backend.refresh() }
    Shortcut { sequence: "Ctrl+Q"; onActivated: win.close() }

    component Dim: Label {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        opacity: 0.7
        font.pixelSize: 11
    }
    component Paragraph: Label {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
    }
    component Heading: Label {
        Layout.fillWidth: true
        Layout.topMargin: 14
        font.pixelSize: 11
        font.bold: true
        color: theme.accent
    }

    // Right-to-left languages mirror the window; the Translator sets the
    // application's layout direction.
    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            spacing: 6

            // The top line: the search, or the page's name and the way back.
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 34

                TextInput {
                    id: search
                    objectName: "search"
                    anchors.fill: parent
                    visible: win.view === "list"
                    focus: true
                    clip: true
                    verticalAlignment: TextInput.AlignVCenter
                    font.family: win.font.family
                    font.pixelSize: 16
                    color: theme.foreground
                    selectionColor: Qt.alpha(theme.foreground, 0.35)
                    selectedTextColor: theme.foreground
                    Accessible.name: qsTr("Search plugins")
                    Keys.onPressed: event => {
                        const along = event.modifiers === Qt.ShiftModifier
                        if (event.key === Qt.Key_Space)
                            win.toggle(win.selected)
                        else if (along && event.key === Qt.Key_Left)
                            backend.nudge(win.selectedId, -1)
                        else if (along && event.key === Qt.Key_Right)
                            backend.nudge(win.selectedId, 1)
                        else
                            return
                        event.accepted = true
                    }

                    Text {
                        anchors.fill: parent
                        visible: search.text === "" && search.preeditText === ""
                        text: qsTr("Search plugins…")
                        font: search.font
                        color: theme.foreground
                        opacity: 0.58
                        verticalAlignment: Text.AlignVCenter
                    }
                }

                RowLayout {
                    anchors.fill: parent
                    visible: win.view !== "list"
                    spacing: 12

                    ShellButton {
                        objectName: "back"
                        text: win.rightToLeft ? "›" : "‹"
                        Accessible.name: qsTr("Back")
                        onClicked: win.back()
                    }
                    Label {
                        objectName: "title"
                        Layout.fillWidth: true
                        text: win.view === "add" ? qsTr("Add a plugin")
                            : win.view === "remove" ? qsTr("Remove this plugin?")
                            : win.view === "help" ? qsTr("Shortcuts")
                            : win.selected ? win.selected.name : ""
                        textFormat: Text.PlainText
                        font.pixelSize: 16
                        elide: Text.ElideRight
                    }
                    ShellSwitch {
                        visible: win.view === "details"
                        Accessible.name: qsTr("Turn it on or off")
                        enabled: win.selected !== null && (win.selected.canDisable || !win.selected.enabled)
                        checked: win.selected !== null && win.selected.enabled
                        onToggled: backend.setEnabled(win.selectedId, checked)
                    }
                }
            }

            RowLayout {
                objectName: "errorBar"
                visible: backend.error !== ""
                spacing: 12
                Paragraph {
                    objectName: "error"
                    text: backend.error
                    color: theme.colors.red || theme.foreground
                }
                ShellButton {
                    text: "×"
                    Accessible.name: qsTr("Dismiss")
                    onClicked: backend.clearError()
                }
            }

            ListView {
                id: list
                objectName: "list"
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: win.view === "list"
                clip: true
                keyNavigationEnabled: false
                boundsBehavior: Flickable.StopAtBounds
                // A count keeps the rows, and the scroll position, when a
                // plugin changes.
                model: win.shown.length

                delegate: Column {
                    id: row
                    required property int index
                    readonly property var plugin: win.shown[index] || null
                    readonly property bool first: plugin !== null
                        && (index === 0 || win.shown[index - 1].builtIn !== plugin.builtIn)
                    width: ListView.view.width

                    Label {
                        visible: row.first
                        width: parent.width
                        topPadding: row.index === 0 ? 4 : 14
                        bottomPadding: 6
                        leftPadding: 10
                        rightPadding: 10
                        text: row.plugin && row.plugin.builtIn ? qsTr("Included with Omarchy") : qsTr("Your plugins")
                        font.pixelSize: 11
                        font.bold: true
                        color: theme.accent
                    }
                    Rectangle {
                        objectName: row.plugin ? "row:" + row.plugin.id : ""
                        width: parent.width
                        height: 36
                        radius: theme.radius
                        color: Qt.alpha(theme.foreground, row.index === win.selectedIndex ? 0.08 : mouse.containsMouse ? 0.04 : 0)

                        MouseArea {
                            id: mouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                win.select(row.plugin.id)
                                win.view = "details"
                            }
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 12

                            Label {
                                Layout.fillWidth: true
                                text: row.plugin ? row.plugin.name : ""
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                            }
                            Label {
                                text: row.plugin ? win.stateOf(row.plugin) : ""
                                font.pixelSize: 11
                                opacity: 0.58
                            }
                            ShellSwitch {
                                objectName: row.plugin ? "switch:" + row.plugin.id : ""
                                focusPolicy: Qt.NoFocus
                                Accessible.name: row.plugin ? row.plugin.name : ""
                                enabled: row.plugin !== null && (row.plugin.canDisable || !row.plugin.enabled)
                                checked: row.plugin !== null && row.plugin.enabled
                                onToggled: backend.setEnabled(row.plugin.id, checked)
                            }
                        }
                    }
                }

                Label {
                    anchors.centerIn: parent
                    width: parent.width - 32
                    visible: list.count === 0
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    opacity: 0.7
                    text: backend.loaded ? qsTr("No plugin matches your search") : qsTr("Reading the plugins…")
                }
            }

            RowLayout {
                visible: win.view === "list"
                Layout.fillWidth: true
                Layout.topMargin: 6
                spacing: 8
                ShellButton {
                    objectName: "addButton"
                    Layout.fillWidth: true
                    text: qsTr("Add a plugin")
                    onClicked: win.view = "add"
                }
                ShellButton {
                    text: "?"
                    Accessible.name: qsTr("Shortcuts")
                    onClicked: win.view = "help"
                }
            }

            Flickable {
                id: flick
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: win.view !== "list"
                clip: true
                contentHeight: page.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                onVisibleChanged: contentY = 0

                // Takes the keyboard when a page opens, so Tab goes to its
                // first control.
                FocusScope {
                    id: page
                    width: flick.width
                    implicitHeight: details.visible ? details.implicitHeight : other.implicitHeight

                    ColumnLayout {
                        id: details
                        width: parent.width
                        visible: win.view === "details"
                        spacing: 8

                        Paragraph {
                            visible: text !== ""
                            text: win.selected ? win.selected.description : ""
                            opacity: 0.7
                        }

                        Heading {
                            visible: position.visible
                            text: qsTr("Position on the bar")
                        }
                        RowLayout {
                            id: position
                            visible: win.selected !== null && win.selected.widget && win.selected.enabled
                            spacing: 8

                            ShellChoice {
                                objectName: "section"
                                Layout.fillWidth: true
                                Accessible.name: qsTr("Position on the bar")
                                readonly property var values: ["left", "centerBegin", "center", "centerEnd", "right", "tray"]
                                model: values.map(value => win.sectionNames[value])
                                currentIndex: win.selected ? values.indexOf(win.selected.section) : -1
                                onActivated: index => backend.moveTo(win.selectedId, values[index])
                            }
                            // The bar isn't mirrored, so these always point
                            // the way the plugin goes.
                            Row {
                                LayoutMirroring.enabled: false
                                spacing: 8
                                ShellButton {
                                    objectName: "earlier"
                                    text: "←"
                                    Accessible.name: qsTr("Move left")
                                    onClicked: backend.nudge(win.selectedId, -1)
                                }
                                ShellButton {
                                    objectName: "later"
                                    text: "→"
                                    Accessible.name: qsTr("Move right")
                                    onClicked: backend.nudge(win.selectedId, 1)
                                }
                            }
                        }

                        Heading {
                            visible: form.count > 0
                            text: qsTr("Settings")
                        }
                        Dim {
                            visible: form.count > 0 && win.selected !== null && !win.selected.enabled
                            text: qsTr("Turn the plugin on to change its settings.")
                        }
                        Repeater {
                            id: form
                            model: win.selected && win.formId === win.selectedId ? win.selected.settings.length : 0
                            delegate: SettingField {
                                required property int index
                                Layout.fillWidth: true
                                setting: win.selected && win.selected.settings[index] || {}
                                enabled: win.selected !== null && win.selected.enabled
                                onEdited: value => backend.setSetting(win.selectedId, setting.key, value)
                            }
                        }

                        Heading { text: qsTr("About") }
                        Dim { text: win.selected ? win.selected.id : "" }
                        Dim {
                            text: win.selected ? win.selected.folder : ""
                            wrapMode: Text.WrapAnywhere
                        }
                        Dim {
                            visible: text !== ""
                            text: win.selected ? win.selected.source : ""
                            wrapMode: Text.WrapAnywhere
                        }
                        RowLayout {
                            Layout.topMargin: 8
                            visible: win.selected !== null && win.selected.installed
                            spacing: 8
                            ShellButton {
                                objectName: "update"
                                visible: win.selected !== null && win.selected.source !== ""
                                enabled: !backend.busy
                                text: qsTr("Update")
                                onClicked: backend.update(win.selectedId)
                            }
                            ShellButton {
                                objectName: "remove"
                                text: qsTr("Remove")
                                onClicked: win.view = "remove"
                            }
                        }
                    }

                    ColumnLayout {
                        id: other
                        width: parent.width
                        visible: !details.visible
                        spacing: 12

                        // Adding.
                        ShellField {
                            id: source
                            objectName: "source"
                            Layout.fillWidth: true
                            Layout.topMargin: 8
                            visible: win.view === "add"
                            onVisibleChanged: if (visible) { clear(); backend.clearError() }
                            readOnly: backend.busy
                            placeholderText: qsTr("Git address or plugin folder")
                            onAccepted: win.add()
                        }
                        Dim {
                            visible: win.view === "add"
                            text: qsTr("A plugin is code that can read your files and use your network. Only add plugins from people you trust.")
                        }
                        ShellButton {
                            objectName: "addAccept"
                            visible: win.view === "add"
                            enabled: source.text.trim() !== "" && !backend.busy
                            text: backend.busy ? qsTr("Adding…") : qsTr("Add")
                            onClicked: win.add()
                        }

                        // Removing.
                        Paragraph {
                            Layout.topMargin: 8
                            visible: win.view === "remove"
                            text: !win.selected ? ""
                                : win.selected.source !== ""
                                ? qsTr("%1 and its folder are deleted. You can add it again from its git address.").arg(win.selected.name)
                                : qsTr("%1 leaves the list. A folder that was copied here is kept as a hidden backup.").arg(win.selected.name)
                        }
                        RowLayout {
                            visible: win.view === "remove"
                            spacing: 8
                            ShellButton {
                                text: qsTr("Cancel")
                                onClicked: win.back()
                            }
                            ShellButton {
                                objectName: "removeAccept"
                                text: qsTr("Remove")
                                onClicked: {
                                    backend.remove(win.selectedId)
                                    win.view = "list"
                                }
                            }
                        }

                        // The shortcuts.
                        Repeater {
                            model: [
                                { keys: qsTr("Type"), action: qsTr("Search") },
                                { keys: "↑ ↓", action: qsTr("Select a plugin") },
                                { keys: "Enter", action: qsTr("Open its settings") },
                                { keys: "Space", action: qsTr("Turn it on or off") },
                                { keys: "Shift ← →", action: qsTr("Move it along the bar") },
                                { keys: "Delete", action: qsTr("Remove the open plugin") },
                                { keys: "Ctrl N", action: qsTr("Add a plugin") },
                                { keys: "F5", action: qsTr("Read the plugins again") },
                                { keys: "Esc", action: qsTr("Clear the search, go back or close") },
                                { keys: "F1", action: qsTr("Show or hide the shortcuts") },
                                { keys: "Ctrl Q", action: qsTr("Quit") }
                            ]
                            delegate: RowLayout {
                                required property var modelData
                                visible: win.view === "help"
                                Label {
                                    Layout.preferredWidth: 100
                                    text: modelData.keys
                                    color: theme.accent
                                }
                                Paragraph { text: modelData.action }
                            }
                        }
                    }
                }
            }
        }
    }

    // The plugins from before adding, to open the new one when it shows up.
    property var before: []
    function add() {
        if (source.text.trim() === "" || backend.busy)
            return
        before = backend.plugins.map(plugin => plugin.id)
        backend.add(source.text)
    }
    Connections {
        target: backend
        function onAdded() { win.view = "list" }
        function onPluginsChanged() {
            if (win.before.length === 0)
                return
            const added = backend.plugins.find(plugin => !win.before.includes(plugin.id))
            if (added) {
                win.before = []
                search.clear()
                win.select(added.id)
                win.view = "details"
            }
        }
    }
}
