import QtQuick
import qs.Commons
import qs.Commons as Commons

// A name and explanation on the left, controls on the right.
Rectangle {
    id: row
    property string title: ""
    property string detail: ""
    property bool urgent: false
    default property alias controls: holder.data

    width: parent ? parent.width : 0
    height: Math.max(texts.implicitHeight, holder.implicitHeight) + Style.space(9)
    radius: Style.cornerRadius
    color: Style.normalFillFor(Commons.Color.menu.text, Commons.Color.accent)

    Column {
        id: texts
        anchors { left: parent.left; right: holder.left; verticalCenter: parent.verticalCenter
                  leftMargin: Style.space(10); rightMargin: Style.space(8) }
        spacing: Style.space(2)
        Label { width: parent.width; elide: Text.ElideRight; text: row.title }
        Label {
            width: parent.width
            visible: text !== ""
            wrapMode: Text.Wrap
            text: row.detail
            color: row.urgent ? Commons.Color.urgent : Commons.Color.menu.text
            opacity: 0.65
            font.pixelSize: Style.font.caption
        }
    }
    Row {
        id: holder
        anchors { right: parent.right; verticalCenter: parent.verticalCenter; rightMargin: Style.space(8) }
        spacing: Style.spacing.md
    }
}
