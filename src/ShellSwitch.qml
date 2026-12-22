import QtQuick
import QtQuick.Templates as T

// The on/off switch of Omarchy's panels: a square track, or a pill when the
// desktop rounds its corners.
T.Switch {
    id: control
    implicitWidth: 42
    implicitHeight: 28
    opacity: enabled ? 1 : 0.4
    focusPolicy: Qt.TabFocus
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    indicator: Rectangle {
        anchors.centerIn: parent
        width: 42
        height: 22
        radius: theme.radius > 0 ? height / 2 : 0
        color: control.checked ? theme.accent : Qt.alpha(theme.foreground, control.hovered ? 0.08 : 0.04)
        border.color: control.visualFocus ? theme.foreground
            : control.checked ? theme.accent : Qt.alpha(theme.foreground, 0.4)

        Rectangle {
            readonly property bool atEnd: control.checked !== control.mirrored
            x: atEnd ? parent.width - width - 4 : 4
            y: 4
            width: 14
            height: 14
            radius: theme.radius > 0 ? height / 2 : 0
            color: control.checked ? theme.accentForeground : theme.foreground
            Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
        }
    }
}
