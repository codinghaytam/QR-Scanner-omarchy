import QtQuick
import QtQuick.Templates as T

T.SpinBox {
    id: control
    implicitWidth: 120
    implicitHeight: 28
    leftPadding: 28
    rightPadding: 28
    editable: true
    opacity: enabled ? 1 : 0.4
    validator: IntValidator { bottom: control.from; top: control.to }

    background: Rectangle {
        radius: theme.radius
        color: Qt.alpha(theme.foreground, 0.04)
        border.color: control.activeFocus ? theme.accent : Qt.alpha(theme.foreground, 0.4)
    }
    contentItem: TextInput {
        text: control.displayText
        font: control.font
        color: theme.foreground
        selectionColor: Qt.alpha(theme.foreground, 0.35)
        selectedTextColor: theme.foreground
        horizontalAlignment: TextInput.AlignHCenter
        verticalAlignment: TextInput.AlignVCenter
        readOnly: !control.editable
        validator: control.validator
        inputMethodHints: control.inputMethodHints
    }
    component Step: Rectangle {
        property alias text: sign.text
        property bool hot: false
        implicitWidth: 28
        implicitHeight: 28
        radius: theme.radius
        color: Qt.alpha(theme.foreground, hot ? 0.12 : 0)
        Text {
            id: sign
            anchors.centerIn: parent
            font: control.font
            color: theme.foreground
        }
    }
    down.indicator: Step {
        x: control.mirrored ? control.width - width : 0
        text: "−"
        hot: control.down.hovered
    }
    up.indicator: Step {
        x: control.mirrored ? 0 : control.width - width
        text: "+"
        hot: control.up.hovered
    }
}
