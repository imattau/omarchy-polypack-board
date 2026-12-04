import QtQuick
import qs.Commons
import qs.Commons as Commons
import "BoardLogic.js" as Logic

// The skills agents have proposed and use; everything that needs the human's decision is done here.
FocusScope {
    id: view
    property var board: null
    readonly property var skills: board ? Logic.sortSkills(board.skills) : []

    function takeFocus() { view.forceActiveFocus(); }

    Keys.onPressed: function (event) {
        if (event.key !== Qt.Key_Escape) return;
        if (board.pendingChange) { board.pendingChange = null; board.setMessage("", false); }
        else board.openSkills(false);
        event.accepted = true;
    }

    Label {
        anchors.centerIn: parent
        width: parent.width * 0.8
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        visible: view.skills.length === 0
        text: view.board && view.board.skillsError !== "" ? view.board.skillsError
            : "No skills yet. Agents propose them with skill_propose; nothing is used until you approve it."
        opacity: 0.7
    }

    ListView {
        anchors.fill: parent
        clip: true
        spacing: Style.spacing.md
        // Cards keep whether they are open while the list is read again.
        model: view.skills.length
        cacheBuffer: 100000
        delegate: SkillCard {
            required property int index
            width: ListView.view.width
            board: view.board
            skill: view.skills[index] || null
        }
    }
}
