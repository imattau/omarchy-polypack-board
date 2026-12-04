import Quickshell
import Quickshell.Io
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
    onOpenedChanged: panel.visible = opened

    readonly property string bin: Quickshell.env("POLYPACK_BOARD_BIN") || "polypack-board"
    property string project: Quickshell.env("POLYPACK_BOARD_PROJECT") || "default"
    property var projects: []
    property bool killed: false
    property bool reachable: true
    property var tasks: []  // the rows shown
    property var allTasks: []  // including sub-tasks of folded ones
    property var folded: []  // ids of tasks whose sub-tasks are hidden
    property var thread: []
    property var openNotes: []  // runs of an agent's working notes that have been opened
    readonly property var threadRows: Logic.threadRows(thread, openNotes)
    property string copied: ""  // the entry just copied, so its button can say so
    property string activity: ""
    property bool showActivity: false  // the agent's raw output, folded behind one line
    property int tick: 0
    readonly property string activityStatus: Logic.activityLine(selectedTask, activity, showActivity, tick)
    property var agents: []
    property bool listAgents: false
    property int selected: 0
    property string sortMode: "status"
    property bool showArchive: false  // the list shows archived tasks instead
    property string wanted: ""  // a task to select once it is listed
    property alias input: prompt.text
    property bool showSettings: false
    property bool showSkills: false
    property var skills: []
    property string skillsError: ""
    property bool showProject: false  // the New project screen
    property var folderList: null
    property string folderError: ""
    property var projectFolders: ({})  // project -> the folder its agents work in
    readonly property bool onBoard: !showSettings && !showSkills && !showProject
    property var settings: null
    property var modelLists: ({})  // agent -> the model names it offers
    property string settingsError: ""
    property var pendingChange: null
    readonly property var agentNames: Logic.mentionable(agents)
    readonly property var suggestions: Logic.completions(input, agentNames, agents)
    property int suggestion: 0
    onInputChanged: suggestion = 0
    property string message: ""
    property bool messageIsError: false
    property var pendingCommand: null
    property real nowSec: Date.now() / 1000

    readonly property var selectedTask: (selected >= 0 && selected < tasks.length) ? tasks[selected] : null
    readonly property string selectedId: selectedTask ? selectedTask.id : ""
    onSelectedIdChanged: { showActivity = false; openNotes = []; }
    function toggleNotes(key) {
        var at = threadView.contentY;
        openNotes = Logic.toggleFold(openNotes, key);
        Qt.callLater(function () { threadView.contentY = at; });
    }

    // ---- open / close, same contract as the first-party overlays ----
    function open(payloadJson) {
        var payload = Logic.parseJson(payloadJson, {});
        if (payload && payload.project) root.project = String(payload.project);
        opened = true;
        input = "";
        pendingCommand = null;
        pendingChange = null;
        showSettings = false;
        showSkills = false;
        showProject = false;
        showArchive = false;
        tasks = [];
        allTasks = [];
        setMessage("", false);
        refresh();
        projectsProc.running = true;
        agentsProc.running = true;
        refreshSkills();
        focusPrompt();
    }
    function focusPrompt() {
        Qt.callLater(function () {
            if (!root.opened) return;
            if (root.showSettings) settingsView.takeFocus();
            else if (root.showSkills) skillsView.takeFocus();
            else if (root.showProject) projectView.takeFocus();
            else prompt.forceActiveFocus();
        });
    }
    function openSettings(value) {
        showSettings = value;
        showSkills = false;
        showProject = false;
        pendingChange = null;
        pendingCommand = null;
        input = "";
        setMessage("", false);
        if (value) refreshSettings();
        focusPrompt();
    }
    function openSkills(value) {
        openSettings(false);
        showSkills = value;
        if (value) refreshSkills();
        focusPrompt();
    }
    function openProject(value) {
        openSettings(false);
        showProject = value;
        if (value) {
            folderList = null;
            projectsProc.running = true;
            browse("");
        }
        focusPrompt();
    }
    function browse(path) {
        if (foldersProc.running) return;
        pendingChange = null;
        setMessage("", false);
        foldersProc.command = Logic.argv(bin, project, ["projects", "folders"].concat(path ? [path] : []));
        foldersProc.running = true;
    }
    function addProject(folder, name, copy) {
        if (actionProc.running) return;
        actionProc.select = false;
        actionProc.adding = true;
        actionProc.command = Logic.addProjectArgv(bin, project, folder, name, copy);
        actionProc.running = true;
        setMessage(copy ? "Copying the repository..." : "Adding the project...", false);
    }
    function removeProject(name) {
        var id = "project-remove:" + name;
        if (pendingChange !== id) {
            pendingChange = id;
            setMessage("Agents stop being launched for " + name + ". Its folder and board are kept.  Press again to confirm, Esc to abort.", true);
            return;
        }
        pendingChange = null;
        if (actionProc.running) return;
        actionProc.select = false;
        actionProc.command = Logic.argv(bin, project, ["projects", "remove", name]);
        actionProc.running = true;
        setMessage("Applying...", false);
    }
    function refreshSkills() {
        if (skillsProc.running) return;
        skillsProc.command = Logic.argv(bin, project, ["skills", "list"]);
        skillsProc.running = true;
    }
    function skillChange(skill, action, target, text) {
        var id = Logic.skillChangeId(skill, action, target), warning = Logic.skillConfirmText(action, skill);
        if (warning !== "" && pendingChange !== id) {
            pendingChange = id;
            setMessage(warning + "  Press again to confirm, Esc to abort.", true);
            return;
        }
        pendingChange = null;
        if (actionProc.running) return;
        actionProc.select = false;
        actionProc.command = Logic.skillArgv(bin, project, skill, action, target, text);
        actionProc.running = true;
        setMessage("Applying...", false);
    }
    property var modelQueue: []  // asked for and not yet answered; the first is being asked
    function listModels(agent) {
        if (modelLists[agent] !== undefined || modelQueue.indexOf(agent) >= 0) return;
        modelQueue = modelQueue.concat([agent]);
        if (modelQueue.length === 1) askModels();
    }
    function askModels() {
        if (!modelQueue.length) return;
        modelsProc.command = Logic.argv(bin, project, ["models", modelQueue[0]]);
        modelsProc.running = true;
    }
    function refreshSettings() {
        if (settingsProc.running) return;
        settingsProc.command = Logic.argv(bin, project, ["settings"]);
        settingsProc.running = true;
    }
    // A change from the settings screen; risky ones must be asked for twice.
    function change(id, key, value, agent) {
        var warning = Logic.confirmText(key, value, agent);
        if (warning !== "" && pendingChange !== id) {
            pendingChange = id;
            setMessage(warning + "  Press again to confirm, Esc to abort.", true);
            return;
        }
        pendingChange = null;
        if (actionProc.running) return;
        actionProc.command = agent ? Logic.agentArgv(bin, project, key, agent)
            : key === "kill" ? Logic.argv(bin, project, [value === "on" ? "kill" : "unkill"])
            : key.indexOf("merge_") === 0 ? Logic.mergeArgv(bin, project, key, value)
            : Logic.settingArgv(bin, project, key, value);
        actionProc.running = true;
        setMessage("Applying...", false);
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
        if (!listProc.running) {
            listProc.archived = showArchive;
            listProc.running = true;
        }
        refreshThread();
        if (showSettings) refreshSettings();
        if (showSkills) refreshSkills();
    }
    function refreshThread() {
        if (selectedId !== "" && !activityProc.running) {
            activityProc.taskId = selectedId;
            activityProc.command = Logic.argv(bin, project, ["activity", selectedId]);
            activityProc.running = true;
        }
        if (selectedId === "" || showProc.running) return;
        showProc.taskId = selectedId;
        showProc.command = Logic.argv(bin, project, ["show", selectedId]);
        showProc.running = true;
    }
    function onList(text) {
        var previous = selectedId;
        var target = wanted !== "" ? wanted : previous;
        var parsed = Logic.parseJson(text, null);
        if (!parsed) return;
        allTasks = Logic.sortTasks(parsed, sortMode);
        if (wanted !== "") folded = Logic.reveal(folded, allTasks, wanted);
        tasks = Logic.visibleTasks(allTasks, folded);
        var keep = -1;
        for (var i = 0; i < tasks.length; i++) if (tasks[i].id === target) keep = i;
        if (keep >= 0) wanted = "";
        selected = keep >= 0 ? keep : Math.min(selected, Math.max(0, tasks.length - 1));
        // Only another task clears the activity line: emptying it on every refresh made it blink and
        // resize the thread under it.
        if (selectedId !== previous) { thread = []; activity = ""; }
        refreshThread();
    }
    function onShow(text) {
        var parsed = Logic.parseJson(text, null);
        if (!parsed) return;
        var next = parsed.map(Logic.threadEntry);
        // Rebuilding an unchanged thread every refresh would drop a text selection and the scroll position.
        if (JSON.stringify(next) === JSON.stringify(thread)) return;
        thread = next;
        Qt.callLater(showLatest);
    }
    // The start of the latest answer, so it reads from the top; the end while an agent is still working.
    function showLatest() {
        var from = selectedTask && selectedTask.metadata.status === "claimed" ? -1 : Logic.readFrom(threadRows);
        threadView.forceLayout();
        if (from < 0) threadView.positionViewAtEnd();
        else threadView.positionViewAtIndex(from, ListView.Beginning);
    }
    function onProjects(text) {
        var parsed = Logic.parseJson(text, null);
        if (!parsed) return;
        projects = parsed.projects || [];
        projectFolders = parsed.folders || {};
        killed = parsed.kill === true;
        if (projects.length && projects.indexOf(project) < 0 && !Quickshell.env("POLYPACK_BOARD_PROJECT"))
            switchProject(projects[0]);
    }
    function cycleSort() {
        var current = selectedId;
        sortMode = Logic.nextSort(sortMode);
        saveView();
        allTasks = Logic.sortTasks(allTasks, sortMode);
        showRows(current);
        refresh();
    }
    function saveView() { viewFile.setText(JSON.stringify({ sort: sortMode, folded: folded }) + "\n"); }
    function showRows(keep) {
        tasks = Logic.visibleTasks(allTasks, folded);
        for (var i = 0; i < tasks.length; i++) if (tasks[i].id === keep) selected = i;
    }
    // Hides or shows the sub-tasks under the selected task, if it has any.
    function toggleThread() {
        if (!selectedTask || Logic.subCount(selectedTask, allTasks) === 0) return;
        var current = selectedId;
        folded = Logic.toggleFold(folded, current);
        saveView();
        showRows(current);
    }
    function copyEntry(entry) {
        if (copyProc.running) return;
        copyProc.command = ["wl-copy", "--type", "text/plain", "--", entry.text];  // argv only, never a shell
        copyProc.entry = Logic.entryKey(entry);
        copyProc.running = true;
    }
    function viewArchive(value) {
        showSettings = false;
        showSkills = false;
        showProject = false;
        showArchive = value;
        pendingCommand = null;
        wanted = "";
        input = "";
        tasks = [];
        allTasks = [];
        thread = [];
        activity = "";
        selected = 0;
        setMessage("", false);
        refresh();
        focusPrompt();
    }
    function switchProject(name) {
        if (name === project) return;
        project = name;
        tasks = [];
        allTasks = [];
        thread = [];
        activity = "";
        selected = 0;
        wanted = "";
        refresh();
    }
    function select(index) {
        if (index < 0 || index >= tasks.length || index === selected) return;
        if (pendingCommand && pendingCommand.type === "archive") { pendingCommand = null; setMessage("", false); }
        selected = index;
        wanted = "";
        thread = [];
        activity = "";
        refreshThread();
    }

    // ---- commands ----
    function run(command) {
        if (command.type === "error") { setMessage(command.message, true); return; }
        if (command.type === "none") return;
        if (showArchive && !Logic.allowedInArchive(command.type)) {
            setMessage("This is the archive. Restore the task, or press Ctrl+H to go back to the board.", true);
            return;
        }
        if (command.type === "restore" && !showArchive) { setMessage("Open the archive first (Ctrl+H)", true); return; }
        if (command.type === "archived") { viewArchive(!showArchive); return; }
        if (command.type === "settings") { openSettings(true); return; }
        if (command.type === "skills") { openSkills(true); return; }
        if (command.type === "project") { openProject(true); return; }
        if (command.type === "agents") {
            listAgents = true;
            input = "";
            setMessage("Checking agents...", false);
            agentsProc.running = true;
            return;
        }
        if (command.type === "archive") command.task = command.name === "done" ? "" : selectedId;
        if (Logic.needsConfirm(command) && !(pendingCommand && pendingCommand.type === command.type
                && pendingCommand.task === command.task
                && pendingCommand.action === command.action && pendingCommand.name === command.name)) {
            pendingCommand = command;
            setMessage(Logic.confirmPrompt(command), true);
            return;
        }
        pendingCommand = null;
        if (command.type === "approve" && selectedTask && !selectedTask.metadata.planned)
            command.plan = Logic.shownPlan(thread);
        var argv = Logic.commandArgv(bin, project, command, selectedId);
        if (!argv || actionProc.running) return;
        actionProc.select = command.type === "all" || (command.type === "new" && !command.text);
        actionProc.command = argv;
        actionProc.running = true;
        input = "";
        setMessage("Sending...", false);
    }
    // A blank task, selected, so that the next message describes it. Anything typed is kept.
    function newTask() {
        var typed = input;
        run({ type: "new", text: "" });
        input = typed;
        focusPrompt();
    }
    function accept(index) {
        if (index < 0 || index >= suggestions.length) return;
        prompt.text = Logic.complete(prompt.text, suggestions[index]);
        prompt.cursorPosition = prompt.text.length;
    }
    function submit() {
        // Re-pressing Enter on a pending confirmation re-parses the same text.
        var text = input !== "" ? input : (pendingCommand ? "/" + (pendingCommand.action || pendingCommand.type)
            + (pendingCommand.name ? " " + pendingCommand.name : "") : "");
        run(Logic.parseInput(text, selectedTask !== null, agentNames));
    }

    FileView {  // remembers how you like the task list
        id: viewFile
        path: Quickshell.env("HOME") + "/.local/state/polypack-board/view.json"
        printErrors: false
        onLoaded: {
            var saved = Logic.parseJson(text(), {});
            if (Logic.SORTS.indexOf(saved.sort) >= 0) root.sortMode = saved.sort;
            if (Array.isArray(saved.folded)) root.folded = saved.folded.map(String);
            root.showRows(root.selectedId);
        }
    }
    Process {
        id: listProc
        property bool archived: false
        // Last activity costs a lookup per task, so it is only asked for when sorting by it.
        command: Logic.argv(root.bin, root.project, ["list"].concat(root.showArchive ? ["--archived"] : [],
                                                                   root.sortMode === "updated" ? ["--activity"] : []))
        // A listing started before switching between board and archive is out of date.
        stdout: StdioCollector { onStreamFinished: if (listProc.archived === root.showArchive) root.onList(text) }
        onExited: function (exitCode) {
            root.reachable = exitCode === 0;
            // The view was switched while this ran: list again now rather than at the next tick.
            if (listProc.archived !== root.showArchive) Qt.callLater(root.refresh);
        }
    }
    Process {
        id: showProc
        property string taskId: ""
        // A thread asked for before the selection changed is not shown.
        stdout: StdioCollector { onStreamFinished: if (showProc.taskId === root.selectedId) root.onShow(text) }
        onExited: if (showProc.taskId !== root.selectedId) Qt.callLater(root.refreshThread)
    }
    Process {
        id: projectsProc
        command: Logic.argv(root.bin, root.project, ["projects"])
        stdout: StdioCollector { onStreamFinished: root.onProjects(text) }
    }
    Process {
        id: foldersProc
        stdout: StdioCollector {
            onStreamFinished: {
                var parsed = Logic.parseJson(text, null);
                if (parsed && parsed.folders) root.folderList = parsed;
            }
        }
        stderr: StdioCollector { id: foldersErr; waitForEnd: true }
        onExited: function (exitCode) {
            root.folderError = exitCode === 0 ? "" : "New project needs polypack-mcp 0.1.59 or later, running.";
            if (exitCode !== 0 && root.folderList) root.setMessage(String(foldersErr.text).trim(), true);
        }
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
        id: settingsProc
        stdout: StdioCollector {
            onStreamFinished: {
                var parsed = Logic.parseJson(text, null);
                if (!parsed || !parsed.dispatcher) return;
                root.settings = parsed;
                root.agents = parsed.agents;
                root.killed = parsed.kill === true;
            }
        }
        onExited: function (exitCode) {
            root.settingsError = exitCode === 0 ? "" : "Settings need polypack-mcp 0.1.39 or later, running.";
        }
    }
    Process {
        id: skillsProc
        // Unchanged output is left alone, so open cards and half-typed replies stay as they are.
        property string last: ""
        stdout: StdioCollector {
            onStreamFinished: {
                var parsed = Logic.parseJson(text, null);
                if (!parsed || text === skillsProc.last) return;
                skillsProc.last = text;
                root.skills = parsed;
            }
        }
        onExited: function (exitCode) {
            root.skillsError = exitCode === 0 ? "" : "Skills need polypack-mcp 0.1.55 or later, running.";
        }
    }
    Process {
        id: modelsProc
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.modelQueue.length) return;
                var lists = Object.assign({}, root.modelLists);
                lists[root.modelQueue[0]] = Logic.parseJson(text, []);
                root.modelLists = lists;
                root.modelQueue = root.modelQueue.slice(1);
                Qt.callLater(root.askModels);  // once this process has finished exiting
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
        id: copyProc
        property string entry: ""
        onExited: function (exitCode) {
            if (exitCode === 0) { root.copied = entry; copiedTimer.restart(); }
            else root.setMessage("Could not copy: is wl-clipboard installed?", true);
        }
    }
    Timer { id: copiedTimer; interval: 2000; onTriggered: root.copied = "" }
    Process {
        id: pasteProc
        command: ["wl-paste", "--no-newline", "--type", "text"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.opened || text === "") return;
                var done = Logic.insertPaste(prompt.text, prompt.selectedText === "" ? prompt.cursorPosition : prompt.selectionStart,
                                             prompt.selectedText === "" ? prompt.cursorPosition : prompt.selectionEnd, text);
                prompt.text = done.text;
                prompt.cursorPosition = done.cursor;
                if (root.pendingCommand) { root.pendingCommand = null; root.setMessage("", false); }
            }
        }
    }
    Process {
        id: actionProc
        property bool select: false  // go to the task this makes
        property bool adding: false  // go to the project this makes
        stdout: StdioCollector { id: actionOut; waitForEnd: true }
        stderr: StdioCollector { id: actionErr; waitForEnd: true }
        onExited: function (exitCode) {
            var added = actionProc.adding && exitCode === 0 ? Logic.parseJson(actionOut.text, null) : null;
            actionProc.adding = false;
            if (added) {
                if (root.projects.indexOf(added.name) < 0) root.projects = root.projects.concat([added.name]);
                root.openProject(false);
                root.switchProject(added.name);
                root.setMessage(Logic.addedMessage(added), false);
                projectsProc.running = true;
                return;
            }
            if (exitCode === 0) {
                var made = actionProc.select ? Logic.parseJson(actionOut.text, null) : null;
                if (made && made.id) root.wanted = made.id;
                root.setMessage(!made ? "Sent" : made.metadata.draft ? "Blank task: your first message describes it and starts it"
                                : "Asked every agent; a summary follows the answers", false);
                projectsProc.running = true;
                agentsProc.running = true;
                root.refresh();
            } else {
                var err = String(actionErr.text).trim();
                root.setMessage(err !== "" ? err : "Command failed", true);
            }
        }
    }

    Timer {  // keeps the count on the Skills button current
        interval: 30000
        repeat: true
        running: root.opened && !root.showSkills
        onTriggered: root.refreshSkills()
    }

    Timer {
        interval: 3000
        repeat: true
        running: root.opened
        onTriggered: root.refresh()
    }

    Timer {
        interval: 500
        repeat: true
        running: root.opened && root.selectedTask !== null && root.selectedTask.metadata.status === "claimed"
        onTriggered: root.tick += 1
    }

    // ---- view ----
    // An ordinary window, so the compositor can move, tile or float it and send it to any workspace.
    FloatingWindow {
        id: panel
        title: "Polypack Board"
        visible: false
        color: Commons.Color.menu.background
        implicitWidth: Style.space(960)
        implicitHeight: Style.space(620)
        minimumSize: Qt.size(Style.space(640), Style.space(420))
        // The window maps a moment after open(); focus again once it can take it.
        onBackingWindowVisibleChanged: if (backingWindowVisible) root.focusPrompt()
        // Closed from the compositor (such as Super+W): tell the shell, so the shortcut opens it again.
        onVisibleChanged: if (!visible && root.opened) root.dismiss()

        Rectangle {
            id: card
            anchors.fill: parent
            color: Commons.Color.menu.background
            // Header buttons leave out their shortcuts when the window is too narrow for both.
            readonly property bool narrow: width < Style.space(1150)
            function keys(shortcut) { return narrow ? "" : "  " + shortcut; }

            // Header
            Item {
                id: header
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: Style.spacing.panelPadding }
                height: settingsButton.implicitHeight
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.spacing.xl  // Row children must not use anchors horizontally
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.showSettings ? "Settings" : root.showSkills ? "Skills" : root.showProject ? "New project" : root.showArchive ? "Archive" : "Polypack Board"
                        font.pixelSize: Style.font.heading
                        font.bold: true
                    }
                    Repeater {
                        model: !root.onBoard ? [] : (root.projects.length ? root.projects : [root.project])
                        delegate: Button {
                            required property var modelData
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData
                            selected: modelData === root.project
                            bordered: true
                            foreground: Commons.Color.menu.text
                            fontSize: Style.font.bodySmall
                            onClicked: { root.switchProject(modelData); root.focusPrompt(); }
                        }
                    }
                    Button {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.onBoard
                        text: "+ Project"
                        bordered: true
                        foreground: Commons.Color.menu.text
                        fontSize: Style.font.bodySmall
                        onClicked: root.openProject(true)
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.killed || !root.reachable
                        text: !root.reachable ? "● polypack-mcp unreachable" : "● kill switch on"
                        color: Commons.Color.urgent
                        font.bold: true
                    }
                }
                Button {
                    id: sortButton
                    visible: root.onBoard
                    anchors { right: skillsButton.left; rightMargin: Style.spacing.md; verticalCenter: parent.verticalCenter }
                    text: "Sort: " + root.sortMode + card.keys("Ctrl+S")
                    bordered: true
                    foreground: Commons.Color.menu.text
                    fontSize: Style.font.bodySmall
                    onClicked: { root.cycleSort(); root.focusPrompt(); }
                }
                Button {
                    visible: root.onBoard && !root.showArchive
                    anchors { right: archiveViewButton.left; rightMargin: Style.spacing.md; verticalCenter: parent.verticalCenter }
                    text: "New task" + card.keys("Ctrl+N")
                    bordered: true
                    foreground: Commons.Color.menu.text
                    fontSize: Style.font.bodySmall
                    onClicked: root.newTask()
                }
                Button {
                    id: archiveViewButton
                    visible: root.onBoard
                    anchors { right: sortButton.left; rightMargin: Style.spacing.md; verticalCenter: parent.verticalCenter }
                    text: (root.showArchive ? "Back to board" : "Archive") + card.keys("Ctrl+H")
                    selected: root.showArchive
                    bordered: true
                    foreground: Commons.Color.menu.text
                    fontSize: Style.font.bodySmall
                    onClicked: root.viewArchive(!root.showArchive)
                }
                Button {
                    id: skillsButton
                    visible: !root.showSettings && !root.showProject
                    anchors { right: settingsButton.left; rightMargin: Style.spacing.md; verticalCenter: parent.verticalCenter }
                    text: root.showSkills ? "Back to board" : "Skills"
                        + (Logic.skillsWaiting(root.skills) ? " (" + Logic.skillsWaiting(root.skills) + ")" : "") + card.keys("Ctrl+K")
                    selected: root.showSkills
                    bordered: true
                    foreground: Commons.Color.menu.text
                    fontSize: Style.font.bodySmall
                    onClicked: root.openSkills(!root.showSkills)
                }
                Button {
                    id: settingsButton
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    text: root.showSettings || root.showProject ? "Back to board" : "Settings" + card.keys("Ctrl+,")
                    bordered: true
                    foreground: Commons.Color.menu.text
                    fontSize: Style.font.bodySmall
                    onClicked: root.showProject ? root.openProject(false) : root.openSettings(!root.showSettings)
                }
            }

            SettingsView {
                id: settingsView
                board: root
                visible: root.showSettings
                anchors.fill: body
            }

            ProjectView {
                id: projectView
                board: root
                visible: root.showProject
                anchors.fill: body
            }

            SkillsView {
                id: skillsView
                board: root
                visible: root.showSkills
                anchors.fill: body
            }

            // Task list (left) and thread (right)
            Item {
                id: body
                visible: root.onBoard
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
                    spacing: Style.spacing.xs
                    delegate: Rectangle {
                        id: taskRow
                        required property var modelData
                        required property int index
                        readonly property bool current: index === root.selected
                        readonly property string status: modelData.metadata.status
                        readonly property real indent: modelData.depth ? Style.space(18) : 0
                        readonly property bool finished: status === "done" || status === "cancelled"
                        readonly property color tone: status === "claimed" ? Commons.Color.accent
                            : status === "blocked" ? Commons.Color.urgent : Commons.Color.menu.text
                        width: ListView.view.width
                        height: taskColumn.implicitHeight + Style.space(14)
                        radius: Style.cornerRadius
                        color: current ? Commons.Color.menu.selectedBackground
                            : rowMouse.containsMouse ? Style.hoverFillFor(Commons.Color.menu.text, Commons.Color.accent) : "transparent"
                        MouseArea {
                            id: rowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {  // also folds or unfolds a task that has sub-tasks
                                root.select(index);
                                root.toggleThread();
                                root.focusPrompt();
                            }
                        }
                        Rectangle {  // status dot: hollow until someone is working or it is done
                            x: Style.space(10) + taskRow.indent
                            anchors.verticalCenter: parent.verticalCenter
                            width: Style.space(8); height: width; radius: width / 2
                            color: status === "open" || status === "paused" ? "transparent" : (current ? Commons.Color.menu.selectedText : tone)
                            border.width: 1
                            border.color: current ? Commons.Color.menu.selectedText : tone
                            opacity: finished ? 0.4 : 1
                        }
                        Button {
                            id: archiveButton
                            // The first click of two: the button says that the next one does it.
                            readonly property bool confirming: !!root.pendingCommand && root.pendingCommand.type === "archive"
                                && root.pendingCommand.task === modelData.id
                            z: 1
                            visible: (current || rowMouse.containsMouse || hot) && status !== "claimed"
                            anchors { right: parent.right; rightMargin: Style.space(8); verticalCenter: parent.verticalCenter }
                            text: root.showArchive ? "Restore" : confirming ? "Confirm" : "Archive"
                            selected: confirming
                            bordered: true
                            foreground: confirming ? Commons.Color.urgent
                                : current ? Commons.Color.menu.selectedText : Commons.Color.menu.text
                            fontSize: Style.font.caption
                            onClicked: { root.select(index); root.run({ type: root.showArchive ? "restore" : "archive" }); root.focusPrompt(); }
                        }
                        Column {
                            id: taskColumn
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter
                                      leftMargin: Style.space(28) + taskRow.indent
                                      rightMargin: archiveButton.visible ? archiveButton.width + Style.space(16) : Style.space(10) }
                            spacing: Style.space(3)
                            Label {
                                width: parent.width
                                readonly property int subs: Logic.subCount(modelData, root.allTasks)
                                text: (subs === 0 ? "" : root.folded.indexOf(modelData.id) >= 0 ? "▸ (" + subs + ") " : "▾ ")
                                      + Logic.rowTitle(modelData, root.allTasks)
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                color: current ? Commons.Color.menu.selectedText : Commons.Color.menu.text
                                opacity: finished && !current ? 0.7 : 1
                            }
                            Label {
                                width: parent.width
                                elide: Text.ElideRight
                                text: (Logic.askProgress(root.tasks[index] || modelData, root.allTasks) || (Logic.isDraft(modelData) ? "blank" : status))
                                      + (Logic.taskOwner(modelData) !== "" ? " · " + Logic.taskOwner(modelData) : "")
                                      + (Logic.leaseLeft(root.nowSec, modelData) !== "" ? " · " + Logic.leaseLeft(root.nowSec, modelData) : "")
                                      + " · " + Logic.relTime(root.nowSec, modelData.createdAt) + " ago"
                                color: current ? Commons.Color.menu.selectedText : tone
                                opacity: finished ? 0.55 : 0.75
                                font.pixelSize: Style.font.caption
                            }
                        }
                    }
                    Text {
                        visible: root.tasks.length === 0
                        anchors.centerIn: parent
                        text: root.showArchive ? "Nothing archived." : "No tasks yet.\nType /new <description> and press Enter."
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
                    height: body.height - (activityRow.visible ? activityRow.height + Style.space(8) : 0)
                            - (activityBox.visible ? activityBox.height + Style.space(8) : 0)
                    // The activity line takes room from the bottom: put the reading place back, so that it never
                    // leaves the end of a message, and its copy button, out of sight.
                    onHeightChanged: Qt.callLater(root.showLatest)
                    clip: true
                    spacing: Style.space(8)
                    model: root.threadRows
                    footer: Item { width: 1; height: Style.space(4) }
                    delegate: Rectangle {
                        id: message
                        required property var modelData
                        readonly property bool justCopied: root.copied === Logic.entryKey(modelData)
                        readonly property bool fold: modelData.kind === "notes"  // the line over folded notes
                        readonly property bool aside: modelData.note === true    // one of those notes
                        readonly property bool handed: Logic.readFrom([modelData]) === 0 || Logic.entryTitle(modelData) === "Summary"
                        width: ListView.view.width
                        height: fold ? notesButton.implicitHeight : entry.implicitHeight + Style.space(18)
                        radius: Style.cornerRadius
                        color: fold || aside ? "transparent" : Style.normalFillFor(Commons.Color.menu.text, Commons.Color.accent)
                        Button {
                            id: notesButton
                            visible: message.fold
                            text: (message.modelData.open ? "▾ " : "▸ ") + message.modelData.count
                                  + (message.modelData.count === 1 ? " working note" : " working notes")
                            foreground: Commons.Color.menu.text
                            fontSize: Style.font.caption
                            opacity: 0.7
                            onClicked: { root.toggleNotes(message.modelData.key); root.focusPrompt(); }
                        }
                        Rectangle {  // marks your own words and anything unverified
                            visible: modelData.kind === "steer" || modelData.badge === "UNVERIFIED" || message.handed
                            width: Style.space(3); height: parent.height
                            color: modelData.badge === "UNVERIFIED" ? Commons.Color.urgent : Commons.Color.accent
                        }
                        Column {
                            id: entry
                            visible: !message.fold
                            opacity: message.aside ? 0.6 : 1
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Style.space(9)
                                      leftMargin: Style.space(message.aside ? 24 : 12) }
                            spacing: Style.space(4)
                            Label {
                                width: parent.width
                                elide: Text.ElideRight
                                text: Logic.entryTitle(modelData) + (modelData.who !== "" ? " · " + modelData.who : "")
                                      + (modelData.badge !== "" ? "  [" + modelData.badge + "]" : "")
                                      + " · " + Logic.relTime(root.nowSec, modelData.createdAt) + " ago"
                                color: modelData.badge === "UNVERIFIED" ? Commons.Color.urgent
                                       : modelData.kind === "steer" ? Commons.Color.accent : Commons.Color.menu.text
                                opacity: 0.65
                                font.pixelSize: Style.font.caption
                                font.bold: true
                            }
                            TextEdit {  // read-only, so any part can be selected and copied with Ctrl+C
                                width: parent.width
                                readOnly: true
                                selectByMouse: true
                                textFormat: TextEdit.RichText  // richText escapes the agent's words first
                                wrapMode: TextEdit.Wrap
                                text: Logic.richText(message.modelData.text)
                                color: Commons.Color.menu.text
                                selectionColor: Commons.Color.accent
                                selectedTextColor: Commons.Color.menu.background
                                font.family: Style.font.menuFamily
                                font.pixelSize: Style.font.body
                                onActiveFocusChanged: if (!activeFocus) deselect()
                                Keys.onEscapePressed: root.focusPrompt()
                            }
                            Button {  // small copy icon at the end of every message, as chat interfaces have
                                iconText: message.justCopied ? "\udb80\udd2c" : "\udb80\udd8f"  // check / copy
                                text: message.justCopied ? "Copied" : ""
                                tooltipText: "Copy"
                                foreground: Commons.Color.menu.text
                                fontSize: Style.font.caption
                                iconSize: Style.font.body
                                horizontalPadding: Style.space(4)
                                verticalPadding: Style.space(2)
                                opacity: hot || message.justCopied ? 1 : 0.6
                                onClicked: { root.copyEntry(message.modelData); root.focusPrompt(); }
                            }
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

                // One line for what the selected task's agent is doing; click or Ctrl+O for its output
                Text {
                    id: activityRow
                    visible: text !== ""
                    x: threadView.x
                    width: threadView.width
                    anchors { bottom: activityBox.visible ? activityBox.top : parent.bottom
                              bottomMargin: activityBox.visible ? Style.space(8) : 0 }
                    textFormat: Text.PlainText  // agent output is data
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    text: root.activityStatus
                    color: root.selectedTask && root.selectedTask.metadata.status === "claimed"
                           ? Commons.Color.accent : Commons.Color.menu.text
                    opacity: 0.85
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.bodySmall
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { root.showActivity = !root.showActivity; root.focusPrompt(); }
                    }
                }

                Rectangle {
                    id: activityBox
                    visible: root.showActivity && root.activity !== ""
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
                    visible: root.onBoard && text !== ""
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    text: Logic.agentOffer(root.agents)
                    color: Commons.Color.accent
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.caption
                }

                Flow {
                    width: parent.width
                    visible: root.onBoard && root.suggestions.length > 0
                    spacing: Style.spacing.md
                    Repeater {
                        model: root.suggestions
                        delegate: Button {
                            required property var modelData
                            required property int index
                            text: (Logic.isArgument(root.input) ? "" : "/") + modelData
                            selected: index === root.suggestion
                            bordered: true
                            foreground: Commons.Color.menu.text
                            fontSize: Style.font.bodySmall
                            onClicked: { root.accept(index); root.focusPrompt(); }
                        }
                    }
                }
                TextField {
                    id: prompt
                    visible: root.onBoard
                    width: parent.width
                    focus: true
                    maximumLength: Logic.MAX_INPUT
                    foreground: Commons.Color.menu.text
                    font.family: Style.font.menuFamily
                    placeholderText: root.showArchive ? "Archive: /restore brings the selected task back, Ctrl+H returns to the board"
                        : Logic.isDraft(root.selectedTask) ? "Describe this task and press Enter to start it"
                        : root.selectedTask
                        ? "Steer “" + Logic.taskTitle(root.selectedTask).slice(0, 60) + "”, or type /new, /approve, /pause, /cancel"
                        : "/new <description>, or /new for a blank task"
                    onTextEdited: if (root.pendingCommand) { root.pendingCommand = null; root.setMessage("", false); }
                    Keys.priority: Keys.BeforeItem
                    Keys.onPressed: function (event) {
                        var ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
                        if (event.key === Qt.Key_Escape) {
                            if (root.pendingCommand) { root.pendingCommand = null; root.setMessage("", false); }
                            else if (root.input !== "") root.input = "";
                            else root.dismiss();
                        } else if (ctrl && event.key === Qt.Key_H) {
                            root.viewArchive(!root.showArchive);
                        } else if (ctrl && event.key === Qt.Key_S) {
                            root.cycleSort();
                        } else if (ctrl && event.key === Qt.Key_N) {
                            if (!root.showArchive) root.newTask();
                        } else if (ctrl && event.key === Qt.Key_E) {
                            root.toggleThread();
                        } else if (ctrl && event.key === Qt.Key_O) {
                            root.showActivity = !root.showActivity;
                        } else if (ctrl && event.key === Qt.Key_K) {
                            root.openSkills(true);
                        } else if (ctrl && event.key === Qt.Key_Comma) {
                            root.openSettings(true);
                        } else if ((ctrl && event.key === Qt.Key_V)   // also what Omarchy's Super+V sends
                                   || ((event.modifiers & Qt.ShiftModifier) && event.key === Qt.Key_Insert)) {
                            if (!pasteProc.running) pasteProc.running = true;
                        } else if (ctrl && (event.key === Qt.Key_U || event.key === Qt.Key_W)) {
                            root.input = Logic.editInput(root.input, event.key === Qt.Key_U ? "u" : "w", "", true);
                        } else if (root.suggestions.length && (event.key === Qt.Key_Tab
                                   || ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                       && Logic.enterCompletes(root.input, root.suggestions)))) {
                            root.accept(root.suggestion);
                        } else if (root.suggestions.length && (event.key === Qt.Key_Up || event.key === Qt.Key_Down)) {
                            var count = root.suggestions.length;
                            root.suggestion = (root.suggestion + (event.key === Qt.Key_Down ? 1 : count - 1)) % count;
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
                            return;  // ordinary editing belongs to the field
                        }
                        event.accepted = true;
                    }
                }
                Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    text: root.message !== "" ? root.message
                          : !root.onBoard ? "Tab move   Space/Enter press   Esc back"
                          : root.suggestions.length ? "Tab/Enter complete   Up/Down choose"
                          : "Up/Down select   Tab project   /agent speak to one   Enter send   Ctrl+O activity   Ctrl+K skills   Ctrl+, settings   Esc clear/close"
                    color: root.messageIsError ? Commons.Color.urgent : Commons.Color.menu.text
                    opacity: root.message !== "" ? 1.0 : 0.5
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.caption
                }
            }
        }
    }
}
