import QtQuick
import QtQuick.Templates as T

T.TextField {
    id: control
    implicitWidth: 200
    implicitHeight: 32
    leftPadding: 10
    rightPadding: 10
    verticalAlignment: TextInput.AlignVCenter
    opacity: enabled ? 1 : 0.4
    color: theme.foreground
    selectionColor: Qt.alpha(theme.foreground, 0.35)
    selectedTextColor: theme.foreground
    selectByMouse: true

    background: Rectangle {
        radius: theme.radius
        color: Qt.alpha(theme.foreground, control.activeFocus ? 0.08 : 0.04)
        border.color: control.activeFocus ? theme.accent : Qt.alpha(theme.foreground, 0.4)
    }
    Text {
        anchors.fill: parent
        anchors.leftMargin: control.leftPadding
        anchors.rightMargin: control.rightPadding
        visible: control.text === "" && control.preeditText === ""
        text: control.placeholderText
        font: control.font
        color: theme.foreground
        opacity: 0.58
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
}
