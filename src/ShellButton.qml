import QtQuick
import QtQuick.Templates as T

// A button drawn like the ones in Omarchy's panels.
T.Button {
    id: control
    implicitWidth: Math.max(implicitHeight, label.implicitWidth + 20)
    implicitHeight: 28
    opacity: enabled ? 1 : 0.4
    focusPolicy: Qt.TabFocus
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    readonly property bool hot: hovered || visualFocus
    background: Rectangle {
        radius: theme.radius
        color: Qt.alpha(theme.foreground, control.down ? 0.22 : control.hot ? 0.12 : 0.04)
        border.color: Qt.alpha(control.visualFocus ? theme.accent : theme.foreground, control.visualFocus ? 1 : 0.4)
    }
    contentItem: Text {
        id: label
        text: control.text
        textFormat: Text.PlainText
        font: control.font
        color: theme.foreground
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
}
