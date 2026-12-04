import QtQuick
import qs.Commons
import qs.Commons as Commons
import "BoardLogic.js" as Logic

// One skill: the text in use, versions waiting with what they change, and what agents reported.
Rectangle {
    id: card
    property var board: null
    property var skill: null
    property bool open: false
    property bool showText: false
    readonly property var reports: Logic.skillReports(skill)

    function pending(action, target) { return !!board && board.pendingChange === Logic.skillChangeId(skill, action, target); }
    function act(action, target, text) { board.skillChange(skill, action, target, text); }

    width: parent ? parent.width : 0
    height: body.implicitHeight + Style.space(14)
    radius: Style.cornerRadius
    // A card with something waiting for you stands out: tinted, outlined and marked in the accent colour.
    readonly property bool waiting: !!skill && skill.pending.length > 0
    color: waiting ? Qt.alpha(Commons.Color.accent, 0.12) : Style.normalFillFor(Commons.Color.menu.text, Commons.Color.accent)
    border.width: waiting ? 1 : 0
    border.color: Commons.Color.accent

    Rectangle {
        visible: card.waiting
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        width: Style.space(3)
        color: Commons.Color.accent
    }

    Column {
        id: body
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: Style.space(7) }
        spacing: Style.space(5)

        Item {
            width: parent.width
            height: Math.max(heading.implicitHeight, toggle.implicitHeight)
            Column {
                id: heading
                anchors { left: parent.left; right: toggle.left; rightMargin: Style.space(8) }
                Label {
                    width: parent.width; elide: Text.ElideRight; font.bold: true; text: card.skill ? card.skill.name : ""
                    color: card.waiting ? Commons.Color.accent : Commons.Color.menu.text
                }
                Label {
                    width: parent.width; wrapMode: Text.Wrap; font.pixelSize: Style.font.caption
                    color: card.waiting ? Commons.Color.accent : Commons.Color.menu.text
                    opacity: card.waiting ? 1 : 0.65
                    text: Logic.skillSummary(card.skill)
                }
            }
            SettingButton {
                id: toggle
                anchors.right: parent.right
                text: card.open ? "Close" : "Open"
                onClicked: card.open = !card.open
            }
        }

        Column {
            width: parent.width
            visible: card.open
            spacing: Style.space(5)

            Label { width: parent.width; wrapMode: Text.Wrap; text: Logic.skillWhen(card.skill) }

            Repeater {
                model: card.open && card.skill ? card.skill.pending.length : 0
                delegate: Column {
                    id: proposal
                    required property int index
                    readonly property var item: card.skill.pending[index]
                    readonly property string ref: item.id + ":" + item.revision
                    width: body.width
                    spacing: Style.space(5)
                    Label {
                        font.bold: true; color: Commons.Color.accent; font.pixelSize: Style.font.caption
                        text: Logic.proposalTitle(card.skill, proposal.item)
                    }
                    Label { width: parent.width; wrapMode: Text.WrapAtWordBoundaryOrAnywhere; text: Logic.proposalText(proposal.item) }
                    SectionList { width: proposal.width; parts: Logic.skillParts(proposal.item); reports: card.reports }
                    Row {
                        spacing: Style.spacing.md
                        SettingButton {
                            text: card.pending("approve", proposal.ref) ? "Confirm" : "Approve"
                            onClicked: card.act("approve", proposal.ref)
                        }
                        SettingButton {
                            text: card.pending("dismiss", proposal.ref) ? "Confirm" : "Dismiss"
                            onClicked: card.act("dismiss", proposal.ref)
                        }
                    }
                }
            }

            SettingButton {
                visible: !!card.skill && !!card.skill.current
                text: card.showText ? "Hide the text in use" : "Show the text in use"
                onClicked: card.showText = !card.showText
            }
            Label {
                width: parent.width
                visible: card.showText && !!card.skill && !!card.skill.current
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                text: card.skill ? Logic.inUseText(card.skill.current) : ""
            }
            SectionList {
                width: parent.width
                visible: card.showText && !!card.skill && !!card.skill.current
                parts: card.skill ? Logic.skillParts(card.skill.current) : []
                reports: card.reports
            }

            Label {
                visible: card.reports.length > 0
                text: "Reported by agents (unverified)"; font.bold: true; font.pixelSize: Style.font.caption
            }
            Repeater {
                model: card.open ? card.reports.length : 0
                delegate: Column {
                    id: report
                    required property int index
                    readonly property var item: card.reports[index]
                    property bool replying: false
                    width: body.width
                    spacing: Style.space(4)
                    Label {
                        width: parent.width; wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                        text: Logic.reportTitle(report.item) + "\n" + report.item.note
                    }
                    Label {
                        width: parent.width; wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                        visible: text !== ""; color: Commons.Color.accent
                        text: report.item.humanReplies.map(function (r) { return "You: " + r; }).join("\n")
                    }
                    Row {
                        spacing: Style.spacing.md
                        SettingButton { text: report.replying ? "Cancel reply" : "Reply"; onClicked: report.replying = !report.replying }
                        SettingButton {
                            text: card.pending("dismiss-comment", report.item.id) ? "Confirm" : "Clear"
                            onClicked: card.act("dismiss-comment", report.item.id)
                        }
                    }
                    TextInput {
                        id: answer
                        width: parent.width
                        visible: report.replying
                        onVisibleChanged: if (visible) forceActiveFocus()
                        color: Commons.Color.menu.text
                        font.family: Style.font.menuFamily
                        font.pixelSize: Style.font.body
                        maximumLength: 1000
                        clip: true
                        Rectangle { anchors { left: parent.left; right: parent.right; top: parent.bottom } height: 1; color: Commons.Color.accent }
                        Label { visible: answer.text === ""; opacity: 0.5; text: "Type a reply and press Enter" }
                        onAccepted: {
                            if (text.trim() === "") return;
                            card.act("reply", report.item.id, text.trim());
                            report.replying = false;
                        }
                    }
                }
            }

            Row {
                spacing: Style.spacing.md
                visible: !!card.skill && !!card.skill.current
                SettingButton {
                    visible: card.reports.length > 0
                    text: card.pending("fix", "") ? "Confirm" : "Ask an agent to fix"
                    onClicked: card.act("fix", "")
                }
                SettingButton {
                    visible: !!card.skill && card.skill.project !== null
                    text: card.pending("global", "") ? "Confirm" : "Make global"
                    onClicked: card.act("global", "")
                }
                SettingButton {
                    text: card.pending("retire", "") ? "Confirm" : "Retire"
                    onClicked: card.act("retire", "")
                }
            }
        }
    }
}
