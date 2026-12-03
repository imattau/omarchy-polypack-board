.pragma library

// Pure logic for the board overlay: no QML types, so it can be unit tested with Node.

var STATUS_ORDER = ["claimed", "blocked", "open", "paused", "done", "cancelled"];
var CONFIRM = { cancel: true, kill: true };
var CONTROLS = { pause: true, resume: true, cancel: true };

function statusRank(status) {
    var i = STATUS_ORDER.indexOf(status);
    return i < 0 ? STATUS_ORDER.length : i;
}

function sortTasks(tasks) {
    return tasks.slice().sort(function (a, b) {
        var ra = statusRank(a.metadata.status), rb = statusRank(b.metadata.status);
        if (ra !== rb) return ra - rb;
        var pa = a.metadata.priority || 0, pb = b.metadata.priority || 0;
        if (pa !== pb) return pb - pa;
        return a.createdAt - b.createdAt;
    });
}

function relTime(nowSec, ts) {
    var d = Math.max(0, Math.round(nowSec - ts));
    if (d < 60) return d + "s";
    if (d < 3600) return Math.floor(d / 60) + "m";
    if (d < 86400) return Math.floor(d / 3600) + "h";
    return Math.floor(d / 86400) + "d";
}

function taskTitle(task) {
    return String(task.content).replace(/^\[task\]\s*/, "");
}

function taskOwner(task) {
    return task.metadata.owner || task.metadata.last_owner || "";
}

function leaseLeft(nowSec, task) {
    var lease = task.metadata.lease_until;
    if (task.metadata.status !== "claimed" || typeof lease !== "number") return "";
    var left = Math.round(lease - nowSec);
    return left >= 0 ? "lease " + relTime(left, 0) : "lease expired";
}

function threadEntry(item) {
    var meta = item.metadata || {};
    var kind = meta.kind || "note";
    var who = meta.agent || meta.author || "";
    var badge = "";
    if (kind === "steer" || kind === "control") badge = item.verified ? "you" : "UNVERIFIED";
    var text = String(item.content).replace(/^\[(steer|control)\]\s*/, "");
    return { kind: kind, who: who, badge: badge, text: text, verified: item.verified === true, createdAt: item.createdAt };
}

// Turn what the user typed into a command description.
// Plain text steers the selected task. Slash commands do everything else.
function parseInput(input, hasSelection) {
    var text = String(input).trim();
    if (!text) return { type: "none" };
    if (text.charAt(0) !== "/") {
        if (!hasSelection) return { type: "error", message: "Select a task first (Up/Down), or use /new <text>" };
        return { type: "steer", text: text };
    }
    var m = /^\/(\w+)\s*([\s\S]*)$/.exec(text);
    if (!m) return { type: "error", message: "Unknown command" };
    var name = m[1].toLowerCase(), rest = m[2].trim();
    if (name === "new") {
        return rest ? { type: "new", text: rest } : { type: "error", message: "Usage: /new <task description>" };
    }
    if (CONTROLS[name] || name === "approve") {
        if (!hasSelection) return { type: "error", message: "Select a task first (Up/Down)" };
        return CONTROLS[name] ? { type: "control", action: name } : { type: "approve" };
    }
    if (name === "kill" || name === "unkill") return { type: name };
    return { type: "error", message: "Unknown command /" + name };
}

function needsConfirm(cmd) {
    return cmd.type === "kill" || (cmd.type === "control" && !!CONFIRM[cmd.action]);
}

function describe(cmd) {
    if (cmd.type === "kill") return "stop ALL agents and launching";
    if (cmd.type === "control") return cmd.action + " the selected task";
    return cmd.type;
}

// argv for polypack-board. No shell is involved, so user text is passed verbatim as one argument.
function argv(bin, project, args) {
    return [bin, "--project", project, "--json"].concat(args);
}

function commandArgv(bin, project, cmd, taskId) {
    switch (cmd.type) {
    case "steer": return argv(bin, project, ["steer", taskId, cmd.text]);
    case "new": return argv(bin, project, ["new", cmd.text]);
    case "control": return argv(bin, project, [cmd.action, taskId]);
    case "approve": return argv(bin, project, ["approve", taskId]);
    case "kill": return argv(bin, project, ["kill"]);
    case "unkill": return argv(bin, project, ["unkill"]);
    }
    return null;
}

function parseJson(text, fallback) {
    try { return JSON.parse(text); } catch (e) { return fallback; }
}

function nextProject(projects, current, step) {
    if (!projects.length) return current;
    var i = projects.indexOf(current);
    return projects[((i < 0 ? 0 : i) + step + projects.length) % projects.length];
}

// Typing: returns the new input string, or null if the key is not an edit.
function editInput(current, key, text, ctrl) {
    if (ctrl && key === "u") return "";
    if (ctrl && key === "w") return current.replace(/\s*\S*$/, "");
    if (key === "backspace") return current.slice(0, -1);
    if (!ctrl && text && text.length === 1 && text.charCodeAt(0) >= 32 && text.charCodeAt(0) !== 127) return current + text;
    return null;
}
