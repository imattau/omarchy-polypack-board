import QtQuick
import qs.Commons
import qs.Commons as Commons
import "BoardLogic.js" as Logic

// What would otherwise take `polypack-board` commands or editing the dispatcher config.
FocusScope {
    id: view
    property var board: null
    readonly property var data_: board && board.settings ? board.settings : null
    readonly property var dispatcher: data_ ? data_.dispatcher : null
    readonly property var semantic: data_ ? data_.semantic : { state: "unknown", detail: "" }
    readonly property bool librarianOn: dispatcher ? dispatcher.librarian_hours > 0 : false

    readonly property var tuning: data_ && data_.tuning ? data_.tuning : []  // absent from an older polypack-mcp
    readonly property var merges: data_ && data_.merges ? data_.merges : []
    function takeFocus() { view.forceActiveFocus(); killButton.forceActiveFocus(); }
    // Absent from an older polypack-mcp, whose limit is always on.
    readonly property bool hourlyLimit: !dispatcher || dispatcher.launch_limit !== false
    function pending(id) { return board && board.pendingChange === id; }

    Keys.onPressed: function (event) {
        if (event.key !== Qt.Key_Escape) return;
        if (board.pendingChange) { board.pendingChange = null; board.setMessage("", false); }
        else board.openSettings(false);
        event.accepted = true;
    }

    Label {
        anchors.centerIn: parent
        visible: !view.data_
        text: view.board && view.board.settingsError !== "" ? view.board.settingsError : "Loading settings..."
        opacity: 0.7
    }

    Row {
        anchors.fill: parent
        visible: !!view.data_
        spacing: Style.space(14)

        Flickable {
            width: Math.round((view.width - Style.space(14)) / 2)
            height: view.height
            clip: true
            contentHeight: general.implicitHeight
            Column {
                id: general
                width: parent.width
                spacing: Style.spacing.md

                Label { text: "Safety"; font.bold: true; color: Commons.Color.accent }
                SettingRow {
                    title: "Kill switch"
                    detail: view.board && view.board.killed ? "On: nothing is launched" : "Off: approved tasks are launched"
                    urgent: view.board ? view.board.killed : false
                    SettingButton {
                        id: killButton
                        text: view.pending("kill") ? "Confirm" : view.board && view.board.killed ? "Turn off" : "Turn on"
                        onClicked: view.board.change("kill", "kill", view.board.killed ? "off" : "on")
                    }
                }

                Label { text: "Dispatcher"; font.bold: true; color: Commons.Color.accent; topPadding: Style.space(6) }
                SettingRow {
                    title: "Choosing an agent"
                    detail: "Pace: most spare usage first. Rotate: take turns."
                    Repeater {
                        model: ["pace", "rotate"]
                        delegate: SettingButton {
                            required property var modelData
                            text: modelData
                            selected: view.dispatcher ? view.dispatcher.routing === modelData : false
                            onClicked: view.board.change("routing", "routing", modelData)
                        }
                    }
                }
                Repeater {
                    model: [{ key: "max_concurrent", title: "Agents at once", low: 1, high: 8 },
                            { key: "max_launches_per_hour", title: "Launches per hour", low: 1, high: 60 }]
                    delegate: SettingRow {
                        id: limit
                        required property var modelData
                        // The hourly number means nothing while the limit is off.
                        visible: modelData.key !== "max_launches_per_hour" || view.hourlyLimit
                        readonly property int value: view.dispatcher ? view.dispatcher[modelData.key] : 0
                        title: modelData.title
                        SettingButton {
                            text: "−"
                            onClicked: view.board.change(limit.modelData.key, limit.modelData.key,
                                Logic.step(limit.value, -1, limit.modelData.low, limit.modelData.high))
                        }
                        Label { text: String(limit.value); width: Style.space(24); horizontalAlignment: Text.AlignHCenter
                                anchors.verticalCenter: parent.verticalCenter }
                        SettingButton {
                            text: "+"
                            onClicked: view.board.change(limit.modelData.key, limit.modelData.key,
                                Logic.step(limit.value, 1, limit.modelData.low, limit.modelData.high))
                        }
                    }
                }

                SettingRow {
                    title: "Hourly launch limit: " + (view.hourlyLimit ? "on" : "off")
                    detail: view.hourlyLimit ? "Caps how many agent runs start each hour."
                                             : "No hourly cap. Agents at once still applies."
                    urgent: !view.hourlyLimit
                    SettingButton {
                        text: view.pending("launch_limit") ? "Confirm" : view.hourlyLimit ? "Turn off" : "Turn on"
                        onClicked: view.board.change("launch_limit", "launch_limit", view.hourlyLimit ? "off" : "on")
                    }
                }

                SettingRow {
                    // Absent from an older polypack-mcp, which has no briefings to turn off.
                    visible: !!view.dispatcher && view.dispatcher.briefing !== undefined
                    title: "Brief agents: " + (view.dispatcher && view.dispatcher.briefing ? "on" : "off")
                    detail: "Puts the task thread and related saved records in each launch."
                    SettingButton {
                        text: view.dispatcher && view.dispatcher.briefing ? "Turn off" : "Turn on"
                        onClicked: view.board.change("briefing", "briefing", view.dispatcher.briefing ? "off" : "on")
                    }
                }
                SettingRow {
                    title: "Split new tasks: " + (view.dispatcher && view.dispatcher.planning ? "on" : "off")
                    detail: "One agent lists the steps, you approve once, agents take them in turn."
                    SettingButton {
                        text: view.dispatcher && view.dispatcher.planning ? "Turn off" : "Turn on"
                        onClicked: view.board.change("planning", "planning", view.dispatcher.planning ? "off" : "on")
                    }
                }

                Label { text: "Memory"; font.bold: true; color: Commons.Color.accent; topPadding: Style.space(6) }
                SettingRow {
                    title: "Semantic search: " + view.semantic.state
                    detail: view.semantic.detail
                    urgent: view.semantic.state === "failed"
                    SettingButton {
                        visible: view.semantic.state !== "installing"
                        text: view.pending("semantic") ? "Confirm" : view.semantic.state === "on" ? "Turn off" : "Set up"
                        onClicked: view.board.change("semantic", "semantic", view.semantic.state === "on" ? "off" : "on")
                    }
                }
                // Absent from an older polypack-mcp.
                MemorySize {
                    visible: !!view.data_ && !!view.data_.storage
                    storage: view.data_ ? view.data_.storage || null : null
                    memories: view.data_ ? view.data_.memories || null : null
                    topPadding: Style.space(2)
                    bottomPadding: Style.space(4)
                }
                SettingRow {
                    title: "Daily librarian: " + (view.librarianOn ? "on" : "off")
                    detail: "Merges word-for-word copies, links related memories and proposes other merges. Runs without approval."
                    SettingButton {
                        text: view.pending("librarian") ? "Confirm" : view.librarianOn ? "Turn off" : "Turn on"
                        onClicked: view.board.change("librarian", "librarian", view.librarianOn ? "off" : "on")
                    }
                }
            }
        }

        Flickable {
            width: view.width - x
            height: view.height
            clip: true
            contentHeight: agentList.implicitHeight
            Column {
                id: agentList
                width: parent.width
                spacing: Style.spacing.md
                Label {
                    visible: view.merges.length > 0
                    text: "Merges waiting for you: " + view.merges.length
                    font.bold: true; color: Commons.Color.accent; topPadding: Style.space(6)
                }
                Repeater {
                    // A few at a time; the rest follow as these are decided.
                    model: view.merges.slice(0, 5)
                    delegate: MergeCard {
                        required property var modelData
                        board: view.board
                        merge: modelData
                    }
                }
                Label {
                    visible: view.tuning.length > 0
                    text: "Model and effort for board tasks"; font.bold: true; color: Commons.Color.accent
                }
                Repeater {
                    // By count, so that a refresh does not rebuild a card being typed in.
                    model: view.tuning.length
                    delegate: TuningCard {
                        required property int index
                        board: view.board
                        tuning: view.tuning[index] || null
                    }
                }
                Label { text: "Agents"; font.bold: true; color: Commons.Color.accent }
                Repeater {
                    model: view.data_ ? Logic.listedAgents(view.data_.agents) : []
                    delegate: SettingRow {
                        id: agentRow
                        required property var modelData
                        title: modelData.label
                        detail: Logic.agentState(modelData) + (modelData.unguarded ? " · no permission prompts" : "")
                        urgent: modelData.unguarded === true && modelData.enabled === true
                        Repeater {
                            model: Logic.agentActions(agentRow.modelData)
                            delegate: SettingButton {
                                required property var modelData
                                readonly property string changeId: modelData + ":" + agentRow.modelData.name
                                text: view.pending(changeId) ? "Confirm"
                                    : modelData === "add" ? "Add" : modelData === "remove" ? "Remove" : "Hide"
                                onClicked: view.board.change(changeId, modelData, "", agentRow.modelData)
                            }
                        }
                    }
                }
            }
        }
    }
}
