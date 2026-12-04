import QtQuick
import qs.Commons
import qs.Commons as Commons
import "BoardLogic.js" as Logic

// The sections of one version of a skill, each opened and closed on its own.
Column {
    id: list
    property var parts: []
    property var reports: []
    spacing: Style.space(4)

    Repeater {
        model: list.parts.length
        delegate: Column {
            id: section
            required property int index
            readonly property var item: list.parts[index]
            property var chosen: null
            readonly property bool open: chosen === null ? Logic.partOpen(item) : chosen
            width: list.width
            spacing: Style.space(3)

            Label {
                width: parent.width
                wrapMode: Text.Wrap
                activeFocusOnTab: true
                font.bold: true
                font.underline: activeFocus
                Keys.onSpacePressed: section.chosen = !section.open
                Keys.onReturnPressed: section.chosen = !section.open
                Keys.onEnterPressed: section.chosen = !section.open
                font.pixelSize: Style.font.caption
                text: (section.open ? "▾ " : "▸ ") + Logic.partTitle(section.item, list.reports)
                color: Logic.partOpen(section.item) ? Commons.Color.accent : Commons.Color.menu.text
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: section.chosen = !section.open
                }
            }
            Label {
                x: Style.space(12)
                width: parent.width - x
                visible: section.open
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                text: Logic.partText(section.item)
            }
        }
    }
}
