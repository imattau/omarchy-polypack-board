import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "BoardLogic.js" as Logic

// A new project: pick the folder its agents work in, and the dispatcher is set up for it.
FocusScope {
    id: view
    property var board: null
    readonly property var here: board ? board.folderList : null
    readonly property var served: board ? Logic.servedProjects(board.projectFolders) : []
    readonly property bool usable: !!here && here.refusal === ""
    property bool copy: true  // only offered for a git repository
    readonly property bool copying: !!here && here.git && copy

    function takeFocus() { view.forceActiveFocus(); }
    function pending(id) { return board && board.pendingChange === id; }
    onHereChanged: if (here) nameInput.text = here.name

    Keys.onPressed: function (event) {
        if (event.key !== Qt.Key_Escape) return;
        if (board.pendingChange) { board.pendingChange = null; board.setMessage("", false); }
        else board.openProject(false);
        event.accepted = true;
    }

    Label {
        anchors.centerIn: parent
        visible: !view.here
        text: view.board && view.board.folderError !== "" ? view.board.folderError : "Reading folders..."
        opacity: 0.7
    }

    Row {
        anchors.fill: parent
        visible: !!view.here
        spacing: Style.space(14)

        Column {
            id: browser
            width: Math.round((view.width - Style.space(14)) / 2)
            height: view.height
            spacing: Style.spacing.md
            Row {
                id: place
                width: parent.width
                spacing: Style.spacing.md
                SettingButton {
                    id: up
                    text: "Up"
                    enabled: !!view.here && view.here.parent !== ""
                    onClicked: view.board.browse(view.here.parent)
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - up.width - parent.spacing
                    elide: Text.ElideLeft
                    text: view.here ? view.here.path : ""
                    font.bold: true
                }
            }
            ListView {
                width: parent.width
                height: browser.height - place.height - browser.spacing
                clip: true
                spacing: Style.spacing.xs
                model: view.here ? view.here.folders : []
                delegate: Button {
                    required property var modelData
                    width: ListView.view.width
                    text: Logic.folderTitle(modelData)
                    bordered: true
                    foreground: Commons.Color.menu.text
                    fontFamily: Style.font.menuFamily
                    fontSize: Style.font.bodySmall
                    onClicked: view.board.browse(modelData.path)
                }
            }
        }

        Flickable {
            width: browser.width
            height: view.height
            clip: true
            contentHeight: setup.implicitHeight
            Column {
                id: setup
                width: parent.width
                spacing: Style.spacing.md

                Label { text: "New project in this folder"; font.bold: true; color: Commons.Color.accent }
                Label {
                    width: parent.width
                    wrapMode: Text.Wrap
                    visible: !view.usable
                    text: view.here ? view.here.refusal : ""
                    opacity: 0.7
                }
                SettingRow {
                    visible: view.usable
                    title: "Name"
                    detail: "Lower-case letters, digits and dashes"
                    Rectangle {
                        width: Style.space(170)
                        height: nameInput.implicitHeight + Style.space(8)
                        radius: Style.cornerRadius
                        color: "transparent"
                        border.width: 1
                        border.color: nameInput.activeFocus ? Commons.Color.accent : Commons.Color.menu.text
                        TextInput {
                            id: nameInput
                            anchors { fill: parent; margins: Style.space(4) }
                            clip: true
                            selectByMouse: true
                            color: Commons.Color.menu.text
                            font.family: Style.font.menuFamily
                            font.pixelSize: Style.font.bodySmall
                            onAccepted: create.clicked()
                        }
                    }
                }
                SettingRow {
                    visible: view.usable && view.here.git
                    title: "Where agents work"
                    detail: view.copy ? "On a copy in ~/Work/projects: your folder is not touched. Uncommitted changes are not copied."
                                      : "Directly in this folder: agents change your files."
                    urgent: !view.copy
                    SettingButton { text: "copy"; selected: view.copy; onClicked: view.copy = true }
                    SettingButton { text: "this folder"; selected: !view.copy; onClicked: view.copy = false }
                }
                Label {
                    width: parent.width
                    wrapMode: Text.Wrap
                    visible: view.usable
                    text: Logic.projectNotes(view.board ? view.board.agentNames : [], view.copying)
                    opacity: 0.65
                    font.pixelSize: Style.font.caption
                }
                SettingButton {
                    id: create
                    visible: view.usable
                    text: "Create project"
                    onClicked: view.board.addProject(view.here.path, nameInput.text.trim(), view.copying)
                }

                Label { text: "Projects"; font.bold: true; color: Commons.Color.accent; topPadding: Style.space(10) }
                Repeater {
                    model: view.served
                    delegate: SettingRow {
                        required property var modelData
                        title: modelData.name
                        detail: modelData.folder
                        SettingButton {
                            visible: view.served.length > 1
                            text: view.pending("project-remove:" + modelData.name) ? "Confirm" : "Remove"
                            onClicked: view.board.removeProject(modelData.name)
                        }
                    }
                }
            }
        }
    }
}
