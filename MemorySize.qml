import QtQuick
import qs.Commons
import qs.Commons as Commons
import "BoardLogic.js" as Logic

// How much the memory store holds and what it takes on disk.
Column {
    id: size
    property var storage: null
    property var memories: null
    readonly property var parts: Logic.diskParts(storage)
    readonly property var rows: Logic.contextRows(memories, 6)
    readonly property var shades: [1.0, 0.55, 0.25]

    width: parent ? parent.width : 0
    spacing: Style.space(5)

    Label {
        width: parent.width
        elide: Text.ElideRight
        text: Logic.sizeSummary(size.storage, size.memories)
    }

    // The data on disk, split by what it is.
    Row {
        width: parent.width
        height: Style.space(10)
        visible: size.parts.length > 0
        Repeater {
            model: size.parts
            delegate: Rectangle {
                required property var modelData
                required property int index
                width: size.width * modelData.share
                height: parent.height
                color: Commons.Color.accent
                opacity: size.shades[index % size.shades.length]
            }
        }
    }
    Flow {
        width: parent.width
        spacing: Style.space(12)
        Repeater {
            model: size.parts
            delegate: Row {
                id: key
                required property var modelData
                required property int index
                spacing: Style.space(4)
                Rectangle {
                    width: Style.space(8); height: width
                    anchors.verticalCenter: parent.verticalCenter
                    color: Commons.Color.accent
                    opacity: size.shades[key.index % size.shades.length]
                }
                Label { text: key.modelData.label + " " + Logic.bytes(key.modelData.bytes); font.pixelSize: Style.font.caption }
            }
        }
    }
    Label {
        visible: !!size.storage && size.storage.model > 0
        width: parent.width
        wrapMode: Text.Wrap
        opacity: 0.65
        font.pixelSize: Style.font.caption
        text: size.storage ? "Semantic search model and its runtime take another " + Logic.bytes(size.storage.model) + "." : ""
    }

    // Memories by context, longest bar for the largest.
    Repeater {
        model: size.rows
        delegate: Item {
            id: bar
            required property var modelData
            width: size.width
            height: name.implicitHeight + Style.space(2)
            Label {
                id: name
                width: parent.width * 0.45
                elide: Text.ElideMiddle
                text: bar.modelData.name
                font.pixelSize: Style.font.caption
                anchors.verticalCenter: parent.verticalCenter
            }
            Rectangle {
                x: parent.width * 0.47
                width: Math.max(Style.space(2), parent.width * 0.4 * bar.modelData.share)
                height: Style.space(7)
                anchors.verticalCenter: parent.verticalCenter
                color: Commons.Color.accent
                opacity: 0.6
            }
            Label {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                text: String(bar.modelData.count)
                font.pixelSize: Style.font.caption
            }
        }
    }
}
