import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "BoardLogic.js" as Logic

// Polypack Board: a read-mostly bulletin board for agents coordinating through polypack-mcp.
// Humans watch task threads and steer them by typing. All data goes through the `polypack-board`
// CLI (argv only, never a shell), so this file holds presentation and input handling only.
Item {
    id: root

    // Injected by omarchy-shell.
    property string omarchyPath: Quickshell.env("OMARCHY_PATH")
    property var shell: null
    property var manifest: null

    property bool opened: false

    readonly property string bin: Quickshell.env("POLYPACK_BOARD_BIN") || "polypack-board"
    property string project: Quickshell.env("POLYPACK_BOARD_PROJECT") || "default"
    property var projects: []
    property bool killed: false
    property bool reachable: true
    property var tasks: []
    property var thread: []
    property string activity: ""
    property var agents: []
    property bool listAgents: false
    property int selected: 0
    property string input: ""
    property string message: ""
    property bool messageIsError: false
    property var pendingCommand: null
    property real nowSec: Date.now() / 1000

    readonly property var selectedTask: (selected >= 0 && selected < tasks.length) ? tasks[selected] : null
    readonly property string selectedId: selectedTask ? selectedTask.id : ""

    // ---- open / close, same contract as the first-party overlays ----
    function open(payloadJson) {
        var payload = Logic.parseJson(payloadJson, {});
        if (payload && payload.project) root.project = String(payload.project);
        opened = true;
        input = "";
        pendingCommand = null;
        setMessage("", false);
        refresh();
        projectsProc.running = true;
        agentsProc.running = true;
        Qt.callLater(function () { keyCatcher.forceActiveFocus(); });
    }
    function close() { opened = false; }
    function dismiss() {
        opened = false;
        if (root.shell && typeof root.shell.hide === "function")
            root.shell.hide((root.manifest && root.manifest.id) || "imattau.polypack-board");
    }
    function toggle() { if (opened) dismiss(); else open("{}"); }

    function setMessage(text, isError) { message = text; messageIsError = isError; }

    // ---- data ----
    function refresh() {
        nowSec = Date.now() / 1000;
        if (!listProc.running) listProc.running = true;
        refreshThread();
    }
    function refreshThread() {
        if (selectedId !== "" && !activityProc.running) {
            activityProc.taskId = selectedId;
            activityProc.command = Logic.argv(bin, project, ["activity", selectedId]);
            activityProc.running = true;
        }
        if (selectedId === "" || showProc.running) return;
        showProc.command = Logic.argv(bin, project, ["show", selectedId]);
        showProc.running = true;
    }
    function onList(text) {
        var previous = selectedId;
        var parsed = Logic.parseJson(text, null);
        if (!parsed) return;
        tasks = Logic.sortTasks(parsed);
        var keep = -1;
        for (var i = 0; i < tasks.length; i++) if (tasks[i].id === previous) keep = i;
        selected = keep >= 0 ? keep : Math.min(selected, Math.max(0, tasks.length - 1));
        if (selectedId !== previous) thread = [];
        activity = "";
        refreshThread();
    }
    function onShow(text) {
        var parsed = Logic.parseJson(text, null);
        if (!parsed) return;
        thread = parsed.map(Logic.threadEntry);
        threadView.positionViewAtEnd();
    }
    function onProjects(text) {
        var parsed = Logic.parseJson(text, null);
        if (!parsed) return;
        projects = parsed.projects || [];
        killed = parsed.kill === true;
        if (projects.length && projects.indexOf(project) < 0 && !Quickshell.env("POLYPACK_BOARD_PROJECT"))
            switchProject(projects[0]);
    }
    function switchProject(name) {
        if (name === project) return;
        project = name;
        tasks = [];
        thread = [];
        activity = "";
        selected = 0;
        refresh();
    }
    function select(index) {
        if (index < 0 || index >= tasks.length || index === selected) return;
        selected = index;
        thread = [];
        activity = "";
        refreshThread();
    }

    // ---- commands ----
    function run(command) {
        if (command.type === "error") { setMessage(command.message, true); return; }
        if (command.type === "none") return;
        if (command.type === "agents") {
            listAgents = true;
            input = "";
            setMessage("Checking agents...", false);
            agentsProc.running = true;
            return;
        }
        if (Logic.needsConfirm(command) && !(pendingCommand && pendingCommand.type === command.type
                && pendingCommand.action === command.action && pendingCommand.name === command.name)) {
            pendingCommand = command;
            setMessage("Press Enter again to " + Logic.describe(command) + ", Esc to abort", true);
            return;
        }
        pendingCommand = null;
        var argv = Logic.commandArgv(bin, project, command, selectedId);
        if (!argv || actionProc.running) return;
        actionProc.command = argv;
        actionProc.running = true;
        input = "";
        setMessage("Sending...", false);
    }
    function submit() {
        // Re-pressing Enter on a pending confirmation re-parses the same text.
        var text = input !== "" ? input : (pendingCommand ? "/" + (pendingCommand.action || pendingCommand.type)
            + (pendingCommand.name ? " " + pendingCommand.name : "") : "");
        run(Logic.parseInput(text, selectedTask !== null));
    }

    Process {
        id: listProc
        command: Logic.argv(root.bin, root.project, ["list"])
        stdout: StdioCollector { onStreamFinished: root.onList(text) }
        onExited: function (exitCode) { root.reachable = exitCode === 0; }
    }
    Process {
        id: showProc
        stdout: StdioCollector { onStreamFinished: root.onShow(text) }
    }
    Process {
        id: projectsProc
        command: Logic.argv(root.bin, root.project, ["projects"])
        stdout: StdioCollector { onStreamFinished: root.onProjects(text) }
    }
    Process {
        id: agentsProc
        command: Logic.argv(root.bin, root.project, ["agents"])
        stdout: StdioCollector {
            onStreamFinished: {
                var parsed = Logic.parseJson(text, null);
                if (!parsed) return;
                root.agents = parsed;
                if (root.listAgents) { root.listAgents = false; root.setMessage(Logic.agentSummary(parsed), false); }
            }
        }
    }
    Process {
        id: activityProc
        property string taskId: ""
        stdout: StdioCollector {
            onStreamFinished: {
                if (activityProc.taskId === root.selectedId)
                    root.activity = Logic.activityText(Logic.parseJson(text, []), 8);
            }
        }
    }
    Process {
        id: pasteProc
        command: ["wl-paste", "--no-newline", "--type", "text"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.opened || text === "") return;
                root.input = Logic.pasteInput(root.input, text);
                if (root.pendingCommand) { root.pendingCommand = null; root.setMessage("", false); }
            }
        }
    }
    Process {
        id: actionProc
        stderr: StdioCollector { id: actionErr; waitForEnd: true }
        onExited: function (exitCode) {
            if (exitCode === 0) {
                root.setMessage("Sent", false);
                projectsProc.running = true;
                agentsProc.running = true;
                root.refresh();
            } else {
                var err = String(actionErr.text).trim();
                root.setMessage(err !== "" ? err : "Command failed", true);
            }
        }
    }

    Timer {
        interval: 3000
        repeat: true
        running: root.opened
        onTriggered: root.refresh()
    }

    // ---- view ----
    OverlayWindow {
        id: panel
        shown: root.opened
        WlrLayershell.namespace: "polypack-board"

        Rectangle {
            anchors.fill: parent
            color: Commons.Color.menu.scrim
            MouseArea {
                anchors.fill: parent
                onClicked: root.dismiss()
            }
        }

        Rectangle {
            id: card
            anchors.centerIn: parent
            width: Math.min(Style.space(960), panel.width - Style.gapsOut * 2)
            height: Math.min(Style.space(620), panel.height - Style.gapsOut * 2)
            radius: Style.cornerRadius
            color: Commons.Color.menu.background
            border.color: Commons.Color.menu.border
            border.width: Math.max(1, Style.space(2))

            MouseArea { anchors.fill: parent }  // clicks inside the card must not dismiss

            Item {
                id: keyCatcher
                anchors.fill: parent
                focus: true
                Keys.priority: Keys.BeforeItem
                Keys.onPressed: function (event) {
                    var ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
                    if (event.key === Qt.Key_Escape) {
                        if (root.pendingCommand) { root.pendingCommand = null; root.setMessage("", false); }
                        else if (root.input !== "") root.input = "";
                        else root.dismiss();
                    } else if ((ctrl && event.key === Qt.Key_V)   // also what Omarchy's Super+V sends
                               || ((event.modifiers & Qt.ShiftModifier) && event.key === Qt.Key_Insert)) {
                        if (!pasteProc.running) pasteProc.running = true;
                    } else if (event.key === Qt.Key_Tab) {
                        root.switchProject(Logic.nextProject(root.projects, root.project, 1));
                    } else if (event.key === Qt.Key_Backtab) {
                        root.switchProject(Logic.nextProject(root.projects, root.project, -1));
                    } else if (event.key === Qt.Key_Up) {
                        root.select(root.selected - 1);
                    } else if (event.key === Qt.Key_Down) {
                        root.select(root.selected + 1);
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        root.submit();
                    } else {
                        var keyName = event.key === Qt.Key_Backspace ? "backspace" : (event.text || "").toLowerCase();
                        var edited = Logic.editInput(root.input, keyName, event.text, ctrl);
                        if (edited === null) return;
                        root.input = edited;
                        if (root.pendingCommand) { root.pendingCommand = null; root.setMessage("", false); }
                    }
                    event.accepted = true;
                }
            }

            // Header
            Row {
                id: header
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: Style.spacing.panelPadding }
                spacing: Style.spacing.md  // Row children must not use anchors
                Text {
                    text: "Polypack Board"
                    color: Commons.Color.menu.text
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.heading
                    font.bold: true
                }
                Text {
                    text: root.project + (root.projects.length > 1 ? "  (Tab: next project)" : "")
                    color: Commons.Color.accent
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.body
                }
                Text {
                    visible: root.killed
                    text: "KILL SWITCH ON"
                    color: Commons.Color.urgent
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.body
                    font.bold: true
                }
                Text {
                    visible: !root.reachable
                    text: "polypack-mcp unreachable"
                    color: Commons.Color.urgent
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.body
                }
            }

            // Task list (left) and thread (right)
            Item {
                id: body
                anchors {
                    top: header.bottom; bottom: footer.top; left: parent.left; right: parent.right
                    topMargin: Style.spacing.md; bottomMargin: Style.spacing.md
                    leftMargin: Style.spacing.panelPadding; rightMargin: Style.spacing.panelPadding
                }

                ListView {
                    id: taskView
                    width: Math.round(body.width * 0.42)
                    height: body.height
                    clip: true
                    model: root.tasks
                    currentIndex: root.selected
                    onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                    delegate: Rectangle {
                        required property var modelData
                        required property int index
                        readonly property bool current: index === root.selected
                        width: ListView.view.width
                        height: taskColumn.implicitHeight + Style.space(10)
                        radius: Style.cornerRadius
                        color: current ? Commons.Color.menu.selectedBackground : "transparent"
                        MouseArea { anchors.fill: parent; onClicked: root.select(index) }
                        Column {
                            id: taskColumn
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter
                                      leftMargin: Style.space(8); rightMargin: Style.space(8) }
                            spacing: Style.space(2)
                            Text {
                                width: parent.width
                                text: Logic.taskTitle(modelData)
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: current ? Commons.Color.menu.selectedText : Commons.Color.menu.text
                                font.family: Style.font.menuFamily
                                font.pixelSize: Style.font.body
                            }
                            Text {
                                width: parent.width
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                text: modelData.metadata.status
                                      + (Logic.taskOwner(modelData) !== "" ? "  " + Logic.taskOwner(modelData) : "")
                                      + (Logic.leaseLeft(root.nowSec, modelData) !== "" ? "  " + Logic.leaseLeft(root.nowSec, modelData) : "")
                                      + "  " + Logic.relTime(root.nowSec, modelData.createdAt) + " ago"
                                color: modelData.metadata.status === "claimed" ? Commons.Color.accent
                                       : modelData.metadata.status === "blocked" ? Commons.Color.urgent
                                       : (current ? Commons.Color.menu.selectedText : Commons.Color.menu.text)
                                opacity: modelData.metadata.status === "done" || modelData.metadata.status === "cancelled" ? 0.5 : 0.85
                                font.family: Style.font.menuFamily
                                font.pixelSize: Style.font.caption
                            }
                        }
                    }
                    Text {
                        visible: root.tasks.length === 0
                        anchors.centerIn: parent
                        text: "No tasks yet.\nType /new <description> and press Enter."
                        horizontalAlignment: Text.AlignHCenter
                        color: Commons.Color.menu.text
                        opacity: 0.6
                        font.family: Style.font.menuFamily
                        font.pixelSize: Style.font.body
                    }
                }

                Rectangle {
                    id: divider
                    x: taskView.width + Style.space(8)
                    width: 1
                    height: body.height
                    color: Commons.Color.menu.border
                    opacity: 0.5
                }

                ListView {
                    id: threadView
                    x: divider.x + Style.space(10)
                    width: body.width - x
                    height: body.height - (activityBox.visible ? activityBox.height + Style.space(8) : 0)
                    clip: true
                    spacing: Style.space(8)
                    model: root.thread
                    delegate: Column {
                        required property var modelData
                        width: ListView.view.width
                        spacing: Style.space(2)
                        Text {
                            textFormat: Text.PlainText
                            text: modelData.kind + (modelData.who !== "" ? "  " + modelData.who : "")
                                  + (modelData.badge !== "" ? "  [" + modelData.badge + "]" : "")
                                  + "  " + Logic.relTime(root.nowSec, modelData.createdAt) + " ago"
                            color: modelData.badge === "UNVERIFIED" ? Commons.Color.urgent
                                   : modelData.kind === "steer" ? Commons.Color.accent : Commons.Color.menu.text
                            opacity: modelData.kind === "task" || modelData.kind === "steer" ? 1.0 : 0.7
                            font.family: Style.font.menuFamily
                            font.pixelSize: Style.font.caption
                            font.bold: modelData.kind === "steer"
                        }
                        Text {
                            width: parent.width
                            // Agent-authored text is data: plain text only, never interpreted.
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            text: modelData.text
                            color: Commons.Color.menu.text
                            font.family: Style.font.menuFamily
                            font.pixelSize: Style.font.body
                        }
                    }
                    Text {
                        visible: root.tasks.length > 0 && root.thread.length === 0
                        anchors.centerIn: parent
                        text: "Loading..."
                        color: Commons.Color.menu.text
                        opacity: 0.6
                        font.family: Style.font.menuFamily
                        font.pixelSize: Style.font.body
                    }
                }

                // Latest output of the selected task's background agent
                Rectangle {
                    id: activityBox
                    visible: root.activity !== ""
                    x: threadView.x
                    width: threadView.width
                    height: Math.min(activityLabel.implicitHeight + Style.space(12), Math.round(body.height * 0.4))
                    anchors.bottom: parent.bottom
                    radius: Style.cornerRadius
                    color: "transparent"
                    border.color: Commons.Color.menu.border
                    border.width: 1
                    clip: true
                    Text {
                        id: activityLabel
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Style.space(6) }
                        // Agent output is data: plain text only.
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        text: root.activity
                        color: Commons.Color.menu.text
                        opacity: 0.75
                        font.family: Style.font.menuFamily
                        font.pixelSize: Style.font.caption
                    }
                }
            }

            // Footer: prompt and hints
            Column {
                id: footer
                anchors { bottom: parent.bottom; left: parent.left; right: parent.right; margins: Style.spacing.panelPadding }
                spacing: Style.space(6)

                Text {
                    width: parent.width
                    visible: text !== ""
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    text: Logic.agentOffer(root.agents)
                    color: Commons.Color.accent
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.caption
                }

                Rectangle {
                    width: parent.width
                    height: promptText.implicitHeight + Style.spacing.controlPaddingY * 2
                    radius: Style.cornerRadius
                    color: "transparent"
                    border.color: root.pendingCommand ? Commons.Color.urgent : Commons.Color.menu.border
                    border.width: 1
                    Text {
                        id: promptText
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter
                                  leftMargin: Style.space(10); rightMargin: Style.space(10) }
                        textFormat: Text.PlainText
                        elide: Text.ElideLeft
                        text: root.input !== "" ? root.input + "▌"
                              : (root.selectedTask ? "Steer “" + Logic.taskTitle(root.selectedTask) + "”, or /new, /pause, /resume, /cancel, /approve, /kill"
                                                   : "/new <description>")
                        color: Commons.Color.menu.text
                        opacity: root.input !== "" ? 1.0 : 0.55
                        font.family: Style.font.menuFamily
                        font.pixelSize: Style.font.body
                    }
                }
                Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    text: root.message !== "" ? root.message : "Up/Down select   Tab project   Enter send   Esc clear/close"
                    color: root.messageIsError ? Commons.Color.urgent : Commons.Color.menu.text
                    opacity: root.message !== "" ? 1.0 : 0.5
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.caption
                }
            }
        }
    }
}
