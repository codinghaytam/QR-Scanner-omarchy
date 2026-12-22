import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// One setting from a plugin's manifest, with the control its type calls for.
GridLayout {
    id: field

    // {key, type, label, description, value, options, min, max, step}
    property var setting: ({})
    signal edited(var value)

    readonly property bool wide: ["string", "path", "multiselect"].includes(setting.type)
    columns: wide ? 1 : 2
    columnSpacing: 24
    rowSpacing: 4

    ColumnLayout {
        Layout.fillWidth: true
        Layout.topMargin: 6
        spacing: 2
        Label {
            Layout.fillWidth: true
            text: field.setting.label || ""
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
        }
        Label {
            Layout.fillWidth: true
            visible: text !== ""
            text: field.setting.description || ""
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            font.pixelSize: 12
            opacity: 0.7
        }
    }

    Loader {
        Layout.fillWidth: field.wide
        sourceComponent: ({
            boolean: toggle, integer: number, enum: choice, string: line, path: line, multiselect: choices
        })[field.setting.type] || null
    }

    Component {
        id: toggle
        Switch {
            objectName: "setting:" + field.setting.key
            focusPolicy: Qt.TabFocus
            Accessible.name: field.setting.label || ""
            checked: field.setting.value === true
            onToggled: field.edited(checked)
        }
    }
    Component {
        id: number
        SpinBox {
            objectName: "setting:" + field.setting.key
            editable: true
            Accessible.name: field.setting.label || ""
            Material.roundedScale: theme.radius
            from: field.setting.min ?? 0
            to: field.setting.max ?? 1000000
            stepSize: field.setting.step ?? 1
            value: field.setting.value ?? from
            onValueModified: field.edited(value)
        }
    }
    Component {
        id: choice
        ComboBox {
            objectName: "setting:" + field.setting.key
            implicitWidth: 220
            focusPolicy: Qt.TabFocus
            Accessible.name: field.setting.label || ""
            Material.roundedScale: theme.radius
            textRole: "label"
            valueRole: "value"
            model: field.setting.options
            currentIndex: (field.setting.options || []).findIndex(option => option.value === field.setting.value)
            onActivated: index => field.edited(field.setting.options[index].value)
        }
    }
    Component {
        id: line
        TextField {
            objectName: "setting:" + field.setting.key
            Accessible.name: field.setting.label || ""
            Material.roundedScale: theme.radius
            // Only a changed setting replaces the text, not every refresh.
            readonly property string saved: field.setting.value ?? ""
            onSavedChanged: text = saved
            Component.onCompleted: text = saved
            onEditingFinished: if (text !== saved) field.edited(text)
        }
    }
    Component {
        id: choices
        Column {
            id: column
            readonly property var picked: field.setting.value || []
            Label {
                visible: column.picked.length === 0 && text !== ""
                text: field.setting.noSelectionText || ""
                textFormat: Text.PlainText
                font.pixelSize: 12
                opacity: 0.7
            }
            Repeater {
                model: field.setting.options.length
                CheckBox {
                    required property int index
                    readonly property var option: field.setting.options[index] || {}
                    focusPolicy: Qt.TabFocus
                    text: option.label || ""
                    checked: column.picked.includes(option.value)
                    onToggled: field.edited(field.setting.options.map(one => one.value)
                        .filter(value => value === option.value ? checked : column.picked.includes(value)))
                }
            }
        }
    }
}
