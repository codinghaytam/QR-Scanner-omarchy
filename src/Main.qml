import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 960
    height: 680
    minimumWidth: 720
    minimumHeight: 460
    visible: true
    title: "Omarchy Add-ons"
    color: theme.background

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property color dim: Qt.alpha(theme.foreground, 0.7)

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
    onShownChanged: if (selectedIndex < 0 && shown.length > 0) select(shown[0].id)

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

    function select(id) {
        // Emptying the form first gives each plugin its own fields.
        formId = ""
        selectedId = id
        formId = id
        list.positionViewAtIndex(selectedIndex, ListView.Contain)
    }
    property string formId: ""
    function step(by) {
        const next = Math.max(0, Math.min(shown.length - 1, selectedIndex + by))
        if (shown[next])
            select(shown[next].id)
    }

    // Single-key shortcuts are off while a text field has the keyboard, and the
    // list's keys while any other control has it.
    readonly property bool typing: activeFocusItem !== null && activeFocusItem.cursorRectangle !== undefined
    readonly property bool open: help.visible || addDialog.visible || removeDialog.visible
    readonly property bool listKeys: !open && !typing && (activeFocusItem === null || list.activeFocus)

    Shortcut { sequence: "Up"; enabled: win.listKeys; onActivated: win.step(-1) }
    Shortcut { sequence: "Down"; enabled: win.listKeys; onActivated: win.step(1) }
    Shortcut { sequence: "Space"; enabled: win.listKeys && win.selected !== null; onActivated: win.toggle(win.selected) }
    Shortcut { sequence: "Shift+Left"; enabled: win.listKeys && win.selected !== null; onActivated: backend.nudge(win.selectedId, -1) }
    Shortcut { sequence: "Shift+Right"; enabled: win.listKeys && win.selected !== null; onActivated: backend.nudge(win.selectedId, 1) }
    Shortcut { sequence: "A"; enabled: !win.open && !win.typing; onActivated: addDialog.open() }
    Shortcut { sequence: "Delete"; enabled: win.listKeys && win.selected !== null && win.selected.installed; onActivated: removeDialog.ask() }
    Shortcut { sequence: "/"; enabled: !win.open && !win.typing; onActivated: search.forceActiveFocus() }
    Shortcut { sequence: "F5"; onActivated: backend.refresh() }
    Shortcut { sequence: "Escape"; enabled: !win.open; onActivated: { search.clear(); list.forceActiveFocus() } }
    Shortcut { sequence: "?"; enabled: !win.typing; onActivated: help.opened ? help.close() : help.open() }
    Shortcut { sequence: "Q"; enabled: !win.typing; onActivated: win.close() }

    function toggle(plugin) {
        if (plugin.canDisable || !plugin.enabled)
            backend.setEnabled(plugin.id, !plugin.enabled)
    }

    component Heading: Label {
        Layout.fillWidth: true
        Layout.topMargin: 20
        font.pixelSize: 16
        font.bold: true
    }

    component TextButton: Button {
        flat: true
        focusPolicy: Qt.TabFocus
        Material.roundedScale: theme.radius
    }

    // Right-to-left languages mirror the window; the Translator sets the
    // application's layout direction.
    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            Rectangle {
                objectName: "errorBar"
                Layout.fillWidth: true
                Layout.preferredHeight: errorRow.implicitHeight + 16
                visible: backend.error !== ""
                color: Qt.alpha(theme.colors.red || "#e05050", 0.2)

                RowLayout {
                    id: errorRow
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 8

                    Label {
                        objectName: "error"
                        Layout.fillWidth: true
                        text: backend.error
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                    }
                    ToolButton {
                        text: "✕"
                        focusPolicy: Qt.TabFocus
                        Accessible.name: qsTr("Dismiss")
                        onClicked: backend.clearError()
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                Rectangle {
                    Layout.preferredWidth: 320
                    Layout.fillHeight: true
                    color: theme.colors.lighter_background || theme.background

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 8

                        TextField {
                            id: search
                            objectName: "search"
                            Layout.fillWidth: true
                            Layout.topMargin: 4
                            placeholderText: qsTr("Search plugins")
                            Material.roundedScale: theme.radius
                            onAccepted: list.forceActiveFocus()
                        }

                        ListView {
                            id: list
                            objectName: "list"
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            focus: true
                            clip: true
                            spacing: 2
                            keyNavigationEnabled: false
                            boundsBehavior: Flickable.StopAtBounds
                            // A count keeps the rows, and the scroll position,
                            // when a plugin changes.
                            model: win.shown.length
                            ScrollBar.vertical: ScrollBar {}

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
                                    padding: 12
                                    bottomPadding: 6
                                    text: row.plugin && row.plugin.builtIn ? qsTr("Included with Omarchy") : qsTr("Your plugins")
                                    font.pixelSize: 12
                                    font.bold: true
                                    color: win.dim
                                }
                                Rectangle {
                                    objectName: row.plugin ? "row:" + row.plugin.id : ""
                                    width: parent.width
                                    height: 56
                                    radius: Math.min(4, theme.radius)
                                    color: row.index === win.selectedIndex ? theme.colors.selection : "transparent"

                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: {
                                            list.forceActiveFocus()
                                            win.select(row.plugin.id)
                                        }
                                    }
                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 4

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Label {
                                                Layout.fillWidth: true
                                                text: row.plugin ? row.plugin.name : ""
                                                textFormat: Text.PlainText
                                                elide: Text.ElideRight
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: row.plugin ? win.stateOf(row.plugin) : ""
                                                font.pixelSize: 12
                                                opacity: 0.7
                                                elide: Text.ElideRight
                                            }
                                        }
                                        Switch {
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
                                text: backend.loaded ? qsTr("No plugin matches your search") : qsTr("Reading the plugins…")
                                color: win.dim
                            }
                        }

                        Button {
                            id: addButton
                            objectName: "addButton"
                            Layout.fillWidth: true
                            text: qsTr("Add a plugin")
                            highlighted: true
                            focusPolicy: Qt.TabFocus
                            Material.roundedScale: theme.radius
                            onClicked: addDialog.open()
                            contentItem: Label {
                                text: addButton.text
                                font: addButton.font
                                color: theme.accentForeground
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                        }
                    }
                }

                ScrollView {
                    id: scroll
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentWidth: availableWidth
                    visible: win.selected !== null

                    ColumnLayout {
                        x: 32
                        width: scroll.availableWidth - 64
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.topMargin: 28
                            spacing: 16

                            Label {
                                objectName: "name"
                                Layout.fillWidth: true
                                text: win.selected ? win.selected.name : ""
                                textFormat: Text.PlainText
                                font.pixelSize: 28
                                wrapMode: Text.Wrap
                            }
                            Switch {
                                focusPolicy: Qt.TabFocus
                                text: win.selected && win.selected.widget ? qsTr("On the bar") : qsTr("On")
                                enabled: win.selected !== null && (win.selected.canDisable || !win.selected.enabled)
                                checked: win.selected !== null && win.selected.enabled
                                onToggled: backend.setEnabled(win.selectedId, checked)
                            }
                        }
                        Label {
                            Layout.fillWidth: true
                            visible: text !== ""
                            text: win.selected ? win.selected.description : ""
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                        }

                        Heading {
                            visible: position.visible
                            text: qsTr("Position on the bar")
                        }
                        RowLayout {
                            id: position
                            Layout.fillWidth: true
                            visible: win.selected !== null && win.selected.widget && win.selected.enabled
                            spacing: 8

                            ComboBox {
                                id: section
                                objectName: "section"
                                Layout.preferredWidth: 220
                                focusPolicy: Qt.TabFocus
                                Accessible.name: qsTr("Position on the bar")
                                Material.roundedScale: theme.radius
                                readonly property var values: ["left", "centerBegin", "center", "centerEnd", "right", "tray"]
                                model: values.map(value => win.sectionNames[value])
                                currentIndex: win.selected ? values.indexOf(win.selected.section) : -1
                                onActivated: index => backend.moveTo(win.selectedId, values[index])
                            }
                            TextButton {
                                objectName: "earlier"
                                text: qsTr("Move left")
                                onClicked: backend.nudge(win.selectedId, -1)
                            }
                            TextButton {
                                objectName: "later"
                                text: qsTr("Move right")
                                onClicked: backend.nudge(win.selectedId, 1)
                            }
                        }

                        Heading {
                            visible: form.count > 0
                            text: qsTr("Settings")
                        }
                        Label {
                            Layout.fillWidth: true
                            visible: form.count > 0 && !win.selected.enabled
                            text: qsTr("Turn the plugin on to change its settings.")
                            wrapMode: Text.Wrap
                            color: win.dim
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
                        Label {
                            Layout.fillWidth: true
                            text: win.selected ? win.selected.id : ""
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: win.dim
                        }
                        Label {
                            Layout.fillWidth: true
                            text: win.selected ? win.selected.folder : ""
                            textFormat: Text.PlainText
                            wrapMode: Text.WrapAnywhere
                            color: win.dim
                        }
                        Label {
                            Layout.fillWidth: true
                            visible: text !== ""
                            text: win.selected ? win.selected.source : ""
                            textFormat: Text.PlainText
                            wrapMode: Text.WrapAnywhere
                            color: win.dim
                        }
                        RowLayout {
                            visible: win.selected !== null && win.selected.installed
                            spacing: 8
                            TextButton {
                                objectName: "update"
                                visible: win.selected !== null && win.selected.source !== ""
                                text: qsTr("Update")
                                onClicked: backend.update(win.selectedId)
                            }
                            TextButton {
                                objectName: "remove"
                                text: qsTr("Remove…")
                                onClicked: removeDialog.ask()
                            }
                        }
                        Item { Layout.preferredHeight: 24 }
                    }
                }
                Item {
                    visible: win.selected === null
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                }
            }
        }

        ProgressBar {
            anchors.left: parent.left
            anchors.right: parent.right
            visible: backend.busy
            indeterminate: true
        }
    }

    component Question: Dialog {
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        Material.roundedScale: theme.radius
        // Material's own background leaves the content area see-through with a
        // custom window color.
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection
            radius: theme.radius
        }
        onClosed: list.forceActiveFocus()
    }

    Question {
        id: addDialog
        objectName: "addDialog"
        title: qsTr("Add a plugin")
        // The plugins from before, to select the new one when it shows up.
        property var before: []

        function submit() {
            before = backend.plugins.map(plugin => plugin.id)
            backend.add(source.text)
        }
        onOpened: {
            backend.clearError()
            source.clear()
            source.forceActiveFocus()
        }

        ColumnLayout {
            implicitWidth: 460
            spacing: 12
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            TextField {
                id: source
                objectName: "source"
                Layout.fillWidth: true
                enabled: !backend.busy
                placeholderText: qsTr("Git address or plugin folder")
                Material.roundedScale: theme.radius
                onAccepted: addDialog.submit()
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("A plugin is code that can read your files and use your network. Only add plugins from people you trust.")
            }
            Label {
                Layout.fillWidth: true
                visible: text !== ""
                text: backend.error
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: theme.colors.red || theme.foreground
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                TextButton {
                    text: qsTr("Cancel")
                    onClicked: addDialog.close()
                }
                TextButton {
                    objectName: "addAccept"
                    enabled: source.text.trim() !== "" && !backend.busy
                    text: backend.busy ? qsTr("Adding…") : qsTr("Add")
                    onClicked: addDialog.submit()
                }
            }
        }
    }
    Connections {
        target: backend
        function onAdded() { addDialog.close() }
        function onPluginsChanged() {
            if (addDialog.before.length === 0)
                return
            const added = backend.plugins.find(plugin => !addDialog.before.includes(plugin.id))
            if (added) {
                addDialog.before = []
                search.clear()
                win.select(added.id)
            }
        }
    }

    Question {
        id: removeDialog
        objectName: "removeDialog"
        title: qsTr("Remove this plugin?")
        // Kept from when the question was asked, whatever is selected since.
        property var plugin: null

        function ask() {
            plugin = win.selected
            open()
        }

        ColumnLayout {
            implicitWidth: 420
            spacing: 12
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                text: !removeDialog.plugin ? ""
                    : removeDialog.plugin.source !== ""
                    ? qsTr("%1 and its folder are deleted. You can add it again from its git address.").arg(removeDialog.plugin.name)
                    : qsTr("%1 leaves the list. A folder that was copied here is kept as a hidden backup.").arg(removeDialog.plugin.name)
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                TextButton {
                    text: qsTr("Cancel")
                    onClicked: removeDialog.close()
                }
                TextButton {
                    objectName: "removeAccept"
                    text: qsTr("Remove")
                    onClicked: {
                        backend.remove(removeDialog.plugin.id)
                        removeDialog.close()
                    }
                }
            }
        }
    }

    Popup {
        id: help
        objectName: "help"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        padding: 24
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection
            radius: theme.radius
        }

        ColumnLayout {
            spacing: 8
            // A popup is not an Item and doesn't inherit the window's
            // mirroring, so its content opts in.
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Repeater {
                model: [
                    { keys: "↑ ↓", action: qsTr("Select a plugin") },
                    { keys: "Space", action: qsTr("Turn it on or off") },
                    { keys: "Shift ← →", action: qsTr("Move it along the bar") },
                    { keys: "A", action: qsTr("Add a plugin") },
                    { keys: "Delete", action: qsTr("Remove the selected plugin") },
                    { keys: "/", action: qsTr("Search") },
                    { keys: "Esc", action: qsTr("Clear the search") },
                    { keys: "F5", action: qsTr("Read the plugins again") },
                    { keys: "?", action: qsTr("Show or hide the shortcuts") },
                    { keys: "Q", action: qsTr("Quit") }
                ]
                delegate: RowLayout {
                    required property var modelData
                    spacing: 24

                    Label {
                        Layout.preferredWidth: 80
                        text: modelData.keys
                        color: theme.accent
                        font.bold: true
                    }
                    Label { text: modelData.action }
                }
            }
        }
    }
}
