import QtQuick
import QtQuick.Templates as T

// A dropdown drawn like the ones in Omarchy's panels.
T.ComboBox {
    id: control
    implicitWidth: 180
    implicitHeight: 28
    leftPadding: 10
    rightPadding: 10
    opacity: enabled ? 1 : 0.4
    focusPolicy: Qt.TabFocus
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    background: Rectangle {
        radius: theme.radius
        color: Qt.alpha(theme.foreground, control.hovered || control.popup.visible ? 0.08 : 0.04)
        border.color: control.visualFocus ? theme.accent : Qt.alpha(theme.foreground, 0.4)
    }
    contentItem: Text {
        text: control.displayText
        textFormat: Text.PlainText
        font: control.font
        color: theme.foreground
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        rightPadding: control.mirrored ? 0 : 16
        leftPadding: control.mirrored ? 16 : 0
    }
    indicator: Text {
        x: control.mirrored ? 10 : control.width - width - 10
        height: control.height
        verticalAlignment: Text.AlignVCenter
        text: "▾"
        font: control.font
        color: theme.foreground
        opacity: 0.7
    }
    delegate: T.ItemDelegate {
        id: option
        required property int index
        width: ListView.view.width
        height: 28
        highlighted: control.highlightedIndex === index
        contentItem: Text {
            leftPadding: 10
            rightPadding: 10
            text: control.textAt(option.index)
            textFormat: Text.PlainText
            font: control.font
            color: option.index === control.currentIndex ? theme.accent : theme.foreground
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        background: Rectangle {
            radius: theme.radius
            color: Qt.alpha(theme.foreground, option.highlighted ? 0.08 : 0)
        }
    }
    popup: T.Popup {
        y: control.height + 4
        width: control.width
        height: Math.min(contentItem.implicitHeight + 8, 240)
        padding: 4
        margins: 8
        contentItem: ListView {
            clip: true
            implicitHeight: contentHeight
            model: control.popup.visible ? control.delegateModel : null
            currentIndex: control.highlightedIndex
            boundsBehavior: Flickable.StopAtBounds
        }
        background: Rectangle {
            radius: theme.radius
            color: theme.background
            border.color: Qt.alpha(theme.foreground, 0.4)
        }
    }
}
