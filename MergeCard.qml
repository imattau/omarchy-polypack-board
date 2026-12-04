import QtQuick
import qs.Commons
import qs.Commons as Commons
import "BoardLogic.js" as Logic

// A proposed merge: the text that would be written above the texts it would replace.
Rectangle {
    id: card
    property var board: null
    property var merge: null
    readonly property string ref: merge ? merge.id + ":" + merge.revision : ""
    function pending(action) { return !!board && board.pendingChange === action + ":" + ref; }

    width: parent ? parent.width : 0
    height: body.implicitHeight + Style.space(14)
    radius: Style.cornerRadius
    color: Style.normalFillFor(Commons.Color.menu.text, Commons.Color.accent)

    Column {
        id: body
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: Style.space(7) }
        spacing: Style.space(5)

        Label { text: "New memory"; font.bold: true; font.pixelSize: Style.font.caption }
        Label { width: parent.width; wrapMode: Text.Wrap; textFormat: Text.PlainText; text: card.merge ? card.merge.content : "" }
        Label {
            visible: text !== ""
            width: parent.width
            wrapMode: Text.Wrap
            color: Commons.Color.urgent
            text: card.merge && card.merge.problem ? "Cannot be applied: " + card.merge.problem : ""
        }
        Label {
            visible: !!card.merge && card.merge.sources.length > 0
            text: "Would replace"; font.bold: true; font.pixelSize: Style.font.caption
        }
        Repeater {
            model: card.merge ? card.merge.sources.length : 0
            delegate: Label {
                required property int index
                width: body.width
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                opacity: 0.65
                font.pixelSize: Style.font.caption
                text: "• " + card.merge.sources[index].content
            }
        }
        Row {
            spacing: Style.spacing.md
            SettingButton {
                visible: !!card.merge && !card.merge.problem
                text: card.pending("merge_approve") ? "Confirm" : "Merge"
                onClicked: card.board.change("merge_approve:" + card.ref, "merge_approve", card.ref)
            }
            SettingButton {
                text: "Dismiss"
                onClicked: card.board.change("merge_dismiss:" + card.ref, "merge_dismiss", card.ref)
            }
        }
    }
}
