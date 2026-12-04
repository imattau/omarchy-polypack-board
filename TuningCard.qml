import QtQuick
import qs.Commons
import qs.Commons as Commons
import "BoardLogic.js" as Logic

// The model and effort one agent uses for board runs. "default" leaves it to the agent's own settings.
Rectangle {
    id: card
    property var board: null
    property var tuning: null
    property bool listing: false
    readonly property string agent: tuning ? tuning.name : ""
    readonly property string saved: tuning ? tuning.model : ""
    onSavedChanged: field.text = saved

    function save(key, value) { board.change(key + "." + agent, key + "." + agent, value || "default"); }

    width: parent ? parent.width : 0
    height: body.implicitHeight + Style.space(14)
    radius: Style.cornerRadius
    color: Style.normalFillFor(Commons.Color.menu.text, Commons.Color.accent)

    Column {
        id: body
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: Style.space(7) }
        spacing: Style.space(5)

        Label { width: parent.width; elide: Text.ElideRight; text: Logic.tuningTitle(card.tuning) }

        Row {
            width: parent.width
            spacing: Style.spacing.md
            Item {
                width: parent.width - choose.width - parent.spacing
                height: choose.height
                TextInput {
                    id: field
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                    activeFocusOnTab: true
                    text: card.saved
                    color: Commons.Color.menu.text
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.body
                    maximumLength: 100
                    clip: true
                    onAccepted: { card.listing = false; card.save("model", text.trim()); }
                    Keys.onEscapePressed: { text = card.saved; card.listing = false; focus = false; }
                    Label { visible: field.text === ""; opacity: 0.5; text: "Model: default (type, Enter saves)" }
                }
                Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Commons.Color.accent; opacity: field.activeFocus ? 1 : 0.35 }
            }
            SettingButton {
                id: choose
                text: card.listing ? "Hide" : "Choose"
                onClicked: { card.listing = !card.listing; if (card.listing) card.board.listModels(card.agent); }
            }
        }

        Flow {
            width: parent.width
            visible: card.listing
            spacing: Style.space(4)
            Label {
                visible: text !== ""
                opacity: 0.65; font.pixelSize: Style.font.caption
                text: Logic.modelsNote(card.board ? card.board.modelLists : null, card.agent, field.text, card.saved)
            }
            SettingButton {
                text: "default"
                selected: card.saved === ""
                onClicked: { card.listing = false; field.text = ""; card.save("model", ""); }
            }
            Repeater {
                model: card.listing ? Logic.modelChoices(card.board.modelLists, card.agent, field.text, card.saved) : []
                delegate: SettingButton {
                    required property var modelData
                    text: modelData
                    selected: modelData === card.saved
                    onClicked: { card.listing = false; field.text = modelData; card.save("model", modelData); }
                }
            }
        }

        Flow {
            width: parent.width
            visible: !!card.tuning && card.tuning.efforts.length > 0
            spacing: Style.space(4)
            Label { text: "Effort"; opacity: 0.65; font.pixelSize: Style.font.caption }
            Repeater {
                model: card.tuning ? ["default"].concat(card.tuning.efforts) : []
                delegate: SettingButton {
                    required property var modelData
                    text: modelData
                    selected: !!card.tuning && (card.tuning.effort || "default") === modelData
                    onClicked: card.save("effort", modelData === "default" ? "" : modelData)
                }
            }
        }
    }
}
