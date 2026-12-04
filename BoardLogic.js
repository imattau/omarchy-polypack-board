.pragma library

// Pure logic for the board overlay: no QML types, so it can be unit tested with Node.

var STATUS_ORDER = ["claimed", "blocked", "open", "paused", "done", "cancelled"];
var CONFIRM = { cancel: true, kill: true };
var AGENT_ACTIONS = { add: true, remove: true, ignore: true };
var CONTROLS = { pause: true, resume: true, cancel: true };

function statusRank(status) {
    var i = STATUS_ORDER.indexOf(status);
    return i < 0 ? STATUS_ORDER.length : i;
}

var SORTS = ["status", "created", "updated", "worked"];

function nextSort(current) {
    return SORTS[(SORTS.indexOf(current) + 1) % SORTS.length];
}

// When an agent last had the task: now if one has it, 0 if none ever did.
function workedAt(task) {
    if (task.metadata.status === "claimed") return Number.MAX_VALUE;
    return task.metadata.claimed_at || 0;
}

function compareTasks(a, b, mode) {
    if (mode === "created") return b.createdAt - a.createdAt;
    if (mode === "updated") return (b.activeAt || b.createdAt) - (a.activeAt || a.createdAt);
    if (mode === "worked") return (workedAt(b) - workedAt(a)) || (b.createdAt - a.createdAt);
    var ra = statusRank(a.metadata.status), rb = statusRank(b.metadata.status);
    if (ra !== rb) return ra - rb;
    var pa = a.metadata.priority || 0, pb = b.metadata.priority || 0;
    if (pa !== pb) return pb - pa;
    return a.createdAt - b.createdAt;
}

// "status" (the default) groups by status; the others put the newest first. Sub-tasks
// follow their parent in the order it lists them, marked with depth 1, and a group sorts
// by whichever of its tasks would come first.
function sortTasks(tasks, mode) {
    var byId = {}, subs = {}, tops = [];
    tasks.forEach(function (t) { byId[t.id] = t; });
    tasks.forEach(function (t) {
        var parent = t.metadata.parent;
        t.depth = parent && parent !== t.id && byId[parent] && !byId[parent].metadata.parent ? 1 : 0;
        if (t.depth) (subs[parent] = subs[parent] || []).push(t);
        else tops.push(t);
    });
    function first(top) {
        return (subs[top.id] || []).reduce(function (best, t) {
            return compareTasks(t, best, mode) < 0 ? t : best;
        }, top);
    }
    var out = [];
    tops.sort(function (a, b) { return compareTasks(first(a), first(b), mode); }).forEach(function (top) {
        var order = top.metadata.children || [];
        function place(t) { var i = order.indexOf(t.id); return i < 0 ? order.length : i; }
        out.push(top);
        (subs[top.id] || []).sort(function (a, b) {
            return (place(a) - place(b)) || (a.createdAt - b.createdAt);
        }).forEach(function (t) { out.push(t); });
    });
    return out;
}

function subCount(task, tasks) {
    return tasks.filter(function (t) { return t.depth && t.metadata.parent === task.id; }).length;
}

// The rows to show: sub-tasks of a folded task are left out.
function visibleTasks(sorted, folded) {
    return sorted.filter(function (t) { return !(t.depth && folded.indexOf(t.metadata.parent) >= 0); });
}

function toggleFold(folded, id) {
    return folded.indexOf(id) >= 0 ? folded.filter(function (f) { return f !== id; }) : folded.concat([id]);
}

// The folded list with the given task's parent opened, so that the task can be selected.
function reveal(folded, tasks, id) {
    var hidden = tasks.filter(function (t) { return t.id === id && t.depth; })[0];
    return hidden && folded.indexOf(hidden.metadata.parent) >= 0 ? toggleFold(folded, hidden.metadata.parent) : folded;
}

// Under a question asked of every agent, a row only needs to say whose it is.
function rowTitle(task, tasks) {
    var title = taskTitle(task);
    if (!task.depth) return title;
    var asked = tasks.some(function (t) { return t.id === task.metadata.parent && t.metadata.ask_all; });
    return asked ? title.split(":")[0] : title;
}

function relTime(nowSec, ts) {
    var d = Math.max(0, Math.round(nowSec - ts));
    if (d < 60) return d + "s";
    if (d < 3600) return Math.floor(d / 60) + "m";
    if (d < 86400) return Math.floor(d / 3600) + "h";
    return Math.floor(d / 86400) + "d";
}

// A blank task, made with a bare /new, until its first message describes it.
function isDraft(task) {
    return !!(task && task.metadata && task.metadata.draft);
}

function taskTitle(task) {
    if (isDraft(task)) return "New task";
    if (task.metadata && task.metadata.title) return String(task.metadata.title);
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
    var text = String(item.content).replace(/^\[(steer|control|task)\]\s*/, "");
    var entry = { kind: kind, who: who, badge: badge, text: text, verified: item.verified === true, createdAt: item.createdAt };
    if (kind === "plan") {
        // Shown from the steps themselves, which are what approval signs, never from the reply's own text.
        var steps = Array.isArray(meta.steps) ? meta.steps : [];
        entry.text = steps.map(function (s, i) { return (i + 1) + ". " + s; }).join("\n\n");
        entry.badge = "type /approve to run these";
        entry.plan = item.id + ":" + item.revision;
    }
    // What an agent says along the way, as against what it hands you: shown folded.
    entry.note = !ANSWERS[kind] && kind !== "task" && kind !== "steer" && kind !== "control"
        && !(who === "dispatcher" && /^(Summary of the answers|Your message is saved)/.test(text));
    return entry;
}

var ANSWERS = { result: true, plan: true, blocked: true, handoff: true, answer: true, summary: true };

function entryKey(entry) {
    return entry.createdAt + ":" + entry.kind + ":" + entry.who;
}

// The thread as shown: each run of working notes becomes one line that opens. `open` lists the
// opened runs by the key of their first note.
function threadRows(entries, open) {
    var answered = entries.some(function (e) { return !e.note && e.kind !== "task" && e.kind !== "steer" && e.kind !== "control"; });
    var spoken = -1;  // with nothing handed over yet, an agent's latest reply is the thing to read
    if (!answered) entries.forEach(function (e, i) { if (e.note && e.kind === "reply" && e.who !== "dispatcher") spoken = i; });
    var rows = [], run = [];
    function flush() {
        if (!run.length) return;
        var key = entryKey(run[0]), shown = open.indexOf(key) >= 0;
        rows.push({ kind: "notes", key: key, count: run.length, open: shown, who: "", badge: "", text: "", createdAt: run[0].createdAt });
        if (shown) rows = rows.concat(run);
        run = [];
    }
    entries.forEach(function (e, i) {
        if (e.note && i !== spoken) { run.push(e); return; }
        flush();
        rows.push(i === spoken ? Object.assign({}, e, { note: false }) : e);
    });
    flush();
    return rows;
}

// Where to start reading: the last thing handed over, else the end.
function readFrom(rows) {
    for (var i = rows.length - 1; i >= 0; i--) if (ANSWERS[rows[i].kind]) return i;
    return -1;
}

function entryTitle(entry) {
    var names = { result: "Answer", plan: "Plan", blocked: "Blocked", handoff: "Handed on", task: "Task",
                  steer: "Message", control: "Control", answer: "Answer", summary: "Summary" };
    if (entry.who === "dispatcher" && !entry.note) return /^Summary/.test(entry.text) ? "Summary" : "Notice";
    return names[entry.kind] || entry.kind;
}

// Splits a wall of text where a reader would: before "(a)" style items, and every few sentences.
function breakUp(line) {
    if ((line.match(/\([a-h1-9]\) /g) || []).length > 1) line = line.replace(/\s+(\([a-h1-9]\) )/g, "\n$1");
    return line.split("\n").map(function (part) {
        if (part.length < 420) return part;
        var sentences = part.split(/([.!?]) (?=[A-Z])/), out = "", length = 0;
        for (var i = 0; i < sentences.length; i += 2) {
            var sentence = sentences[i] + (sentences[i + 1] || "");
            if (length > 280) { out += "\n\n"; length = 0; } else if (out) out += " ";
            out += sentence;
            length += sentence.length;
        }
        return out;
    }).join("\n");
}

function escapeHtml(text) {
    return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}

function inline(text) {  // text is already escaped
    return text.split("`").map(function (part, i, all) {
        if (i % 2 && i < all.length - 1) return "<code>" + part + "</code>";
        return (i % 2 ? "`" : "") + part.replace(/\*\*([^*]+)\*\*/g, "<b>$1</b>");
    }).join("");
}

// A little Markdown made readable. Everything is escaped first and only these few tags are added:
// no links, images or HTML from an agent's text ever become markup.
function richText(text) {
    var blocks = [], para = [], code = null;
    function flush() { if (para.length) blocks.push("<p>" + para.join("<br>") + "</p>"); para = []; }
    function pre(lines) { blocks.push("<pre>" + escapeHtml(lines.join("\n")) + "</pre>"); }
    String(text).split("\n").forEach(function (raw) {
        if (/^\s*```/.test(raw)) {
            if (code === null) { flush(); code = []; } else { pre(code); code = null; }
            return;
        }
        if (code !== null) { code.push(raw); return; }
        if (/^\s*\|.*\|\s*$/.test(raw)) { flush(); pre([raw]); return; }
        if (!raw.trim()) { flush(); return; }
        var heading = /^\s*#{1,6}\s+(.*)$/.exec(raw) || /^([A-Z][A-Z ,'()\/-]{5,70}):?$/.exec(raw);
        if (heading) { flush(); blocks.push("<p><b>" + inline(escapeHtml(heading[1])) + "</b></p>"); return; }
        var step = /^(\d+\. )?(Step \d+ of \d+ - [^.]+)\.\s+(.*)$/.exec(raw);
        if (step) {
            flush();
            blocks.push("<p><b>" + escapeHtml((step[1] || "") + step[2]) + "</b></p>");
            raw = step[3];
        }
        breakUp(raw).split("\n").forEach(function (line) {
            if (!line) { flush(); return; }
            var item = /^(\s*)([-*•]|\d+\.|\([a-h1-9]\))\s+(.*)$/.exec(line);
            if (!item) { para.push(inline(escapeHtml(line))); return; }
            var mark = item[2] === "-" || item[2] === "*" ? "•" : item[2];
            para.push(new Array(item[1].length + 1).join("&nbsp;") + "&nbsp;&nbsp;" + mark + " " + inline(escapeHtml(item[3])));
        });
    });
    if (code !== null) pre(code);
    flush();
    return blocks.join("");
}

// Turn what the user typed into a command description.
// Plain text steers the selected task. Slash commands do everything else.
function parseInput(input, hasSelection, agentNames) {
    var text = String(input).trim();
    if (!text) return { type: "none" };
    var everyone = /^\/all(?:\s+([\s\S]*))?$/i.exec(text) || /^(?!\/)([\s\S]*?)\s+\/all$/i.exec(text);
    if (everyone) {
        var question = (everyone[1] || "").trim();
        return question ? { type: "all", text: question } : { type: "error", message: "Usage: /all <question>" };
    }
    var asked = mention(text, agentNames || []);
    if (asked) return asked;
    if (text.charAt(0) !== "/") {
        if (!hasSelection) return { type: "error", message: "Select a task first (Up/Down), or use /new <text>" };
        return { type: "steer", text: text };
    }
    var m = /^\/(\w+)\s*([\s\S]*)$/.exec(text);
    if (!m) return { type: "error", message: "Unknown command" };
    var name = m[1].toLowerCase(), rest = m[2].trim();
    if (name === "new") {
        return { type: "new", text: rest };
    }
    if (CONTROLS[name] || name === "approve") {
        if (!hasSelection) return { type: "error", message: "Select a task first (Up/Down)" };
        return CONTROLS[name] ? { type: "control", action: name } : { type: "approve" };
    }
    if (name === "archive") {
        if (rest.toLowerCase() === "done") return { type: "archive", name: "done" };
        if (rest) return { type: "error", message: "Usage: /archive, or /archive done" };
        return hasSelection ? { type: "archive" } : { type: "error", message: "Select a task first (Up/Down)" };
    }
    if (name === "archived") return { type: "archived" };
    if (name === "restore") return hasSelection ? { type: "restore" } : { type: "error", message: "Select a task first (Up/Down)" };
    if (name === "agents") return { type: "agents" };
    if (name === "settings") return { type: "settings" };
    if (name === "skills") return { type: "skills" };
    if (name === "project") return { type: "project" };
    if (AGENT_ACTIONS[name]) {
        return /^[a-z0-9][\w.-]*$/i.test(rest) ? { type: "agent", action: name, name: rest.toLowerCase() }
                                               : { type: "error", message: "Usage: /" + name + " <agent>" };
    }
    if (name === "kill" || name === "unkill") return { type: name };
    return { type: "error", message: "Unknown command /" + name };
}

// The archive is for looking back: only these work while it is shown.
function allowedInArchive(type) {
    return ["restore", "archived", "settings", "skills", "project", "agents", "error", "none"].indexOf(type) >= 0;
}

function needsConfirm(cmd) {
    return cmd.type === "kill" || cmd.type === "archive" || (cmd.type === "control" && !!CONFIRM[cmd.action])
        || (cmd.type === "agent" && cmd.action === "add");
}

function confirmPrompt(cmd) {
    return (cmd.type === "archive" && cmd.name !== "done" ? "Click Confirm or press Enter again to " : "Press Enter again to ")
        + describe(cmd) + ", Esc to abort";
}

function describe(cmd) {
    if (cmd.type === "kill") return "stop ALL agents and launching";
    if (cmd.type === "archive") return cmd.name === "done" ? "archive every finished task (nothing is deleted)"
                                                         : "archive the selected task (nothing is deleted)";
    if (cmd.type === "agent") return "connect " + cmd.name + " and let the dispatcher launch it";
    if (cmd.type === "control") return cmd.action + " the selected task";
    return cmd.type;
}

// argv for polypack-board. No shell is involved, so user text is passed verbatim as one argument.
function argv(bin, project, args) {
    return [bin, "--project", project, "--json"].concat(args);
}

function addProjectArgv(bin, project, folder, name, copy) {
    return argv(bin, project, ["projects", "add", folder, "--name=" + name].concat(copy ? ["--copy"] : []));
}

function addedMessage(made) {
    return "Added " + made.name + " in " + made.cwd + ". Press Ctrl+N for its first task." + (made.note ? "  " + made.note : "");
}

function folderTitle(folder) {
    return folder.name + (folder.git ? "   (git)" : "");
}

function servedProjects(folders) {
    return Object.keys(folders || {}).sort().map(function (name) { return { name: name, folder: folders[name] }; });
}

function projectNotes(agents, copying) {
    var notes = "One agent works in a project at a time, and only on tasks you approve.";
    if (copying) notes += " Agents cannot push: bring their commits back yourself, with git fetch from the copy.";
    if (agents.indexOf("hermes") >= 0) notes += " Hermes is not held to the project folder.";
    return notes;
}

function mergeArgv(bin, project, key, ref) {
    return argv(bin, project, ["merges", key === "merge_approve" ? "approve" : "dismiss", ref]);
}

function commandArgv(bin, project, cmd, taskId) {
    switch (cmd.type) {
    case "steer": return argv(bin, project, ["steer", taskId, cmd.text]);
    case "new": return argv(bin, project, cmd.text ? ["new", "--", cmd.text] : ["new"]);
    case "ask": return argv(bin, project, ["new", "--agent", cmd.agent, "--", cmd.text]);
    case "control": return argv(bin, project, [cmd.action, taskId]);
    case "archive": return argv(bin, project, cmd.name === "done" ? ["archive", "--older-than", "0"] : ["archive", taskId]);
    case "restore": return argv(bin, project, ["restore", taskId]);
    case "all": return argv(bin, project, ["new", "--all", "--", cmd.text]);
    case "approve": return argv(bin, project, ["approve", taskId].concat(cmd.plan ? ["--plan", cmd.plan] : []));
    case "agent": return argv(bin, project, ["agents", cmd.action, cmd.name]);
    case "kill": return argv(bin, project, ["kill"]);
    case "unkill": return argv(bin, project, ["unkill"]);
    }
    return null;
}

function agentOffer(agents) {
    var names = agents.filter(function (a) { return a.offer; }).map(function (a) { return a.name; });
    if (!names.length) return "";
    return "New agent" + (names.length > 1 ? "s" : "") + " available: " + names.join(", ")
        + "   /add " + names[0] + " or /ignore " + names[0];
}

function agentSummary(agents) {
    return agents.map(function (a) {
        return a.name + " (" + (a.enabled ? "enabled" : !a.supported ? "unsupported" : a.ignored ? "ignored" : "available") + ")";
    }).join(", ") || "No agents found";
}

function activityText(lines, limit) {
    return Array.isArray(lines) ? lines.slice(-limit).join("\n") : "";
}

// What the agent is doing now: its latest tool call, "" before the first one.
function currentStep(activity) {
    var lines = String(activity).split("\n");
    for (var i = lines.length - 1; i >= 0; i--) if (lines[i].indexOf("> ") === 0) return lines[i].slice(2).trim();
    return "";
}

// The one line shown in place of the agent's raw output.
function activityLine(task, activity, expanded, tick) {
    var hint = expanded ? "▾ " : "▸ ";
    if (!task || task.metadata.status !== "claimed") return activity === "" ? "" : hint + "Activity";
    var step = currentStep(activity);
    // Long paths keep their last two parts, where the file name is.
    step = step.replace(/\/(?:[^\/\s]+\/)+([^\/\s]+\/[^\/\s]+)/g, "…/$1");
    return hint + "Thinking" + [".  ", ".. ", "..."][tick % 3] + (step ? "  " + step : "");
}

// Who has still to answer a question asked of every agent; "" for other tasks.
function askProgress(task, tasks) {
    var meta = task.metadata;
    if (!meta.ask_all || !Array.isArray(meta.children)) return "";
    if (meta.status === "done" || meta.status === "cancelled") return "";
    var answers = meta.children.filter(function (id) { return id !== meta.summary; });
    var waiting = [], answered = 0;
    tasks.forEach(function (t) {
        if (answers.indexOf(t.id) < 0) return;
        var status = t.metadata.status;
        if (status === "done") answered++;
        else if (status !== "cancelled") waiting.push(t.metadata.agent + (status === "blocked" ? " (blocked)" : ""));
    });
    return answered + "/" + answers.length + " answered" + (waiting.length ? " · waiting: " + waiting.join(", ") : " · summarising");
}

function parseJson(text, fallback) {
    try { return JSON.parse(text); } catch (e) { return fallback; }
}

function nextProject(projects, current, step) {
    if (!projects.length) return current;
    var i = projects.indexOf(current);
    return projects[((i < 0 ? 0 : i) + step + projects.length) % projects.length];
}

// Pasting: the prompt is one line, so line breaks and tabs become spaces (a paste never submits),
// other control characters are dropped, and the length is capped.
var MAX_INPUT = 4000;

function pasteInput(current, clip) {
    var text = String(clip).replace(/[\r\n\t\u2028\u2029]+/g, " ")
        .replace(/[\u0000-\u001f\u007f-\u009f\u200b-\u200f\u202a-\u202e\u2066-\u2069]/g, "");
    if (!current) text = text.replace(/^\s+/, "");
    return (current + text.replace(/\s+$/, "")).slice(0, MAX_INPUT);
}

// Typing: returns the new input string, or null if the key is not an edit.
function editInput(current, key, text, ctrl) {
    if (ctrl && key === "u") return "";
    if (ctrl && key === "w") return current.replace(/\s*\S*$/, "");
    if (key === "backspace") return current.slice(0, -1);
    if (!ctrl && text && text.length === 1 && text.charCodeAt(0) >= 32 && text.charCodeAt(0) !== 127) return current + text;
    return null;
}

// ---- skills screen ----
// The command-line project of a skill; global ones are found from any project.
function skillProject(skill, project) { return skill && skill.project ? skill.project : project; }
function skillChangeId(skill, action, target) {
    return "skill:" + action + ":" + (skill ? skill.context + "/" + skill.name : "") + ":" + (target || "");
}
function skillArgv(bin, project, skill, action, target, text) {
    var args = ["skills", action, target || skill.name];
    // One "--text=" argument, so that a reply starting with a dash is still text.
    if (action === "reply") args = ["skills", "reply", target, "--text=" + text];
    return argv(bin, skillProject(skill, project), args);
}
function skillConfirmText(action, skill) {
    if (action === "approve") return "Agents will follow this text as an approved skill.";
    if (action === "dismiss") return "Deletes this proposal (a backup is kept).";
    if (action === "retire") return "Withdraws " + skill.name + " from use. Its versions are kept.";
    if (action === "global") return "Every project will be able to use " + skill.name + ".";
    if (action === "fix") return "Creates an approved task: an agent will be launched to propose a fix.";
    if (action === "dismiss-comment") return "Clears this report.";
    return "";
}
function skillReports(skill) {
    return skill ? skill.comments.filter(function (c) { return c.type !== "worked"; }) : [];
}
function skillsWaiting(skills) {
    return (skills || []).reduce(function (n, s) { return n + s.pending.length; }, 0);
}
// Waiting proposals first, then reported problems, then by name.
function sortSkills(skills) {
    return (skills || []).slice().sort(function (a, b) {
        return (b.pending.length > 0) - (a.pending.length > 0)
            || (skillReports(b).length > 0) - (skillReports(a).length > 0)
            || a.name.localeCompare(b.name);
    });
}
function skillSummary(skill) {
    if (!skill) return "";
    var parts = [skill.project || "global",
                 skill.current ? "version " + skill.current.version : skill.history.length ? "retired" : "new"];
    if (skill.pending.length) parts.push(skill.pending.length + " waiting for you");
    var reports = skillReports(skill).length, worked = skill.comments.length - reports;
    if (reports) parts.push(reports + (reports === 1 ? " report" : " reports"));
    if (worked) parts.push("worked " + worked + (worked === 1 ? " time" : " times"));
    return parts.join(" · ");
}
function skillWhen(skill) {
    if (!skill) return "";
    var version = skill.current || skill.pending[0] || skill.history[skill.history.length - 1];
    return version ? "Use when: " + version.when : "";
}
function proposalTitle(skill, proposal) {
    var title = (skill.current ? "Proposed change" : "Proposed skill") + " by " + (proposal.agent || "unknown");
    if (skill.current && proposal.improves !== skill.current.id) title += " · written against an older version";
    return title;
}
// A version's sections one by one; none from an older server, whose text holds them all.
function skillParts(version) { return version && version.parts ? version.parts : []; }
function partReports(part, reports) {
    return (reports || []).filter(function (c) { return c.section === part.title; }).length;
}
// What you would be approving starts open; sections that stay as they are start closed.
function partOpen(part) { return part.text === null || part.status === "new" || part.status === "changed"; }
function partTitle(part, reports) {
    var parts = [part.title];
    if (part.text === null) parts.push("MISSING OR ALTERED");
    else if (part.status) parts.push(part.status === "same" ? "unchanged" : part.status);
    if (part.usedBy && part.usedBy.length) parts.push("also used by " + part.usedBy.join(", "));
    var n = partReports(part, reports);
    if (n) parts.push(n + (n === 1 ? " report" : " reports"));
    return parts.join(" · ");
}
function partText(part) {
    if (part.text === null) return "This section cannot be read as written, so the version cannot be used.";
    // A changed section shows its change; one with only a new memory for the same words shows the words.
    return part.status === "changed" && part.diff ? part.diff : part.text;
}
// The overview of a proposal: its text if new, what changes in it otherwise, and what happens to the list.
function proposalText(proposal) {
    var review = proposal.review;
    if (!review || !skillParts(proposal).length && !review.removed.length) return proposal.changes;
    var lines = [review.overview || "Overview unchanged."];
    if (review.removed.length) lines.push("Sections removed: " + review.removed.join(", "));
    if (review.reordered) lines.push("Sections reordered.");
    return lines.join("\n\n");
}
function inUseText(version) {
    if (!version) return "";
    return skillParts(version).length ? version.steps : version.content;
}
function reportTitle(report) {
    return report.type + " · " + (report.agent || "unknown") + " · " + report.date
        + (report.section ? " · about “" + report.section + "”" : "");
}

// ---- settings screen ----
function settingArgv(bin, project, key, value) {
    return argv(bin, project, ["settings", key, String(value)]);
}

function agentArgv(bin, project, action, agent) {
    var args = ["agents", action, agent.name];
    // Only reached after the user confirms the warning for an agent that never asks permission.
    if (action === "add" && agent.unguarded) args.push("--no-permission-prompts");
    return argv(bin, project, args);
}

function agentState(a) {
    if (a.enabled) return "enabled";
    if (!a.supported) return "not supported yet";
    if (!a.installed) return "not installed";
    if (a.ignored) return "hidden";
    return "available";
}

function agentActions(a) {
    if (a.enabled) return ["remove"];
    if (!a.supported || !a.installed) return [];
    return a.ignored || a.unguarded ? ["add"] : ["add", "ignore"];
}

// The warning to confirm before a change, or "" for changes that need none.
function confirmText(key, value, agent) {
    if (key === "add") return agent.unguarded
        ? agent.name + " has NO permission prompts: tasks will run commands without asking."
        : "Connect " + agent.name + " and let the dispatcher launch it.";
    if (key === "remove") return "Stop launching " + agent.name + ".";
    if (key === "semantic" && value === "on") return "Downloads a local model (about 2 GB) and restarts polypack.";
    if (key === "semantic") return "Turn semantic search off and restart polypack.";
    if (key === "launch_limit" && value === "off") return "NO cap on agent runs per hour: they can use up your quota quickly.";
    if (key === "librarian" && value === "on") return "A daily librarian will run WITHOUT approval and delete word-for-word copies (backed up).";
    if (key === "merge_approve") return "Writes the new memory and deletes the ones it replaces (a backup is kept).";
    if (key === "kill" && value === "on") return "Stop ALL agents and launching.";
    return "";
}

function tuningTitle(t) {
    if (!t) return "";
    var name = t.name.charAt(0).toUpperCase() + t.name.slice(1);
    return name + ": " + (t.model || "default model")
        + (t.efforts.length ? ", " + (t.effort || "default") + " effort" : "");
}
var MODELS_SHOWN = 24;
// What is typed narrows the list; the saved name left in the field does not.
function modelMatches(lists, agent, typed, saved) {
    var all = (lists && lists[agent]) || [], needle = typed === saved ? "" : String(typed).trim().toLowerCase();
    return all.filter(function (m) { return m.toLowerCase().indexOf(needle) >= 0; });
}
function modelChoices(lists, agent, typed, saved) { return modelMatches(lists, agent, typed, saved).slice(0, MODELS_SHOWN); }
function modelsNote(lists, agent, typed, saved) {
    if (!lists || lists[agent] === undefined) return "Asking " + agent + " for its models...";
    if (!lists[agent].length) return agent + " lists no models: type a name and press Enter.";
    var more = modelMatches(lists, agent, typed, saved).length - MODELS_SHOWN;
    return more > 0 ? more + " more: type to narrow" : "";
}

function bytes(n) {
    var units = ["B", "KB", "MB", "GB", "TB"], i = 0;
    n = Number(n) || 0;
    while (n >= 1024 && i < units.length - 1) { n /= 1024; i++; }
    return (i === 0 || n >= 10 ? Math.round(n) : n.toFixed(1)) + " " + units[i];
}

// The memory data on disk by kind, with each kind's share; the model is not memory data.
function diskParts(storage) {
    if (!storage) return [];
    var parts = [{ label: "Memories", bytes: storage.snapshot }, { label: "Change history", bytes: storage.history },
                 { label: "Other", bytes: storage.other }]
        .filter(function (p) { return p.bytes >= 1024; });  // a lock file is not worth a legend entry
    var total = parts.reduce(function (sum, p) { return sum + p.bytes; }, 0);
    parts.forEach(function (p) { p.share = p.bytes / total; });
    return parts;
}

function sizeSummary(storage, memories) {
    var data = storage ? bytes(storage.snapshot + storage.history + storage.other) + " of data" : "";
    var count = memories ? memories.total + (memories.total === 1 ? " memory" : " memories") : "";
    return [count, data].filter(Boolean).join(" · ") || "Size unknown";
}

// The largest contexts; whatever does not fit is summed in one last row.
function contextRows(memories, limit) {
    if (!memories) return [];
    var rows = Object.keys(memories.contexts).map(function (k) { return { name: k, count: memories.contexts[k] }; })
        .sort(function (a, b) { return b.count - a.count || a.name.localeCompare(b.name); });
    if (rows.length > limit) {
        var rest = rows.splice(limit - 1);
        rows.push({ name: rest.length + " other contexts", count: rest.reduce(function (s, r) { return s + r.count; }, 0) });
    }
    var most = rows.reduce(function (m, r) { return Math.max(m, r.count); }, 1);
    rows.forEach(function (r) { r.share = r.count / most; });
    return rows;
}

function step(value, delta, low, high) {
    return Math.min(high, Math.max(low, value + delta));
}

// Insert clipboard text over the selection [start, end) of a one-line field.
function insertPaste(current, start, end, clip) {
    var head = current.slice(0, start), tail = current.slice(end);
    var joined = pasteInput(head, clip);
    var room = Math.max(0, MAX_INPUT - head.length - tail.length);
    var piece = joined.slice(head.length, head.length + room);
    return { text: head + piece + tail, cursor: head.length + piece.length };
}

// Only what Omarchy itself reports as added (polypack-board marks it "listed").
function listedAgents(agents) {
    return agents.filter(function (a) { return a.listed === true; });
}

// ---- speaking to one agent ----
var COMMANDS = ["new", "all", "approve", "pause", "resume", "cancel", "archive", "archived", "restore", "agents", "settings", "skills", "project", "add", "remove", "ignore", "kill", "unkill"];

// Agents that can be spoken to: the ones the dispatcher may launch.
function mentionable(agents) {
    return agents.filter(function (a) { return a.enabled; }).map(function (a) { return a.name; });
}

// "/claude hello" or "hello /claude": a new task for that agent. Null if no enabled agent is named.
function mention(text, names) {
    var first = /^\/([\w.-]+)(?:\s+([\s\S]*))?$/.exec(text);
    var last = /^([\s\S]*?)\s+\/([\w.-]+)$/.exec(text);
    var name, body;
    if (first && names.indexOf(first[1].toLowerCase()) >= 0) {
        name = first[1].toLowerCase();
        body = (first[2] || "").trim();
    } else if (last && names.indexOf(last[2].toLowerCase()) >= 0) {
        name = last[2].toLowerCase();
        body = last[1].trim().replace(/^\/new\s+/, "");
        if (body.charAt(0) === "/") return null;  // an argument of another command, such as /add
    } else {
        return null;
    }
    return body ? { type: "ask", agent: name, text: body }
                : { type: "error", message: "Usage: /" + name + " <message>" };
}

// Agents that make sense as the argument of /add, /remove and /ignore.
function argumentChoices(command, agents) {
    if (command === "archive") return ["done"];
    return agents.filter(function (a) {
        if (command === "remove") return a.enabled;
        var open = a.listed && a.supported && !a.enabled;
        // Agents without permission prompts can only be added from settings, after a warning.
        return command === "add" ? open && !a.unguarded : open && !a.ignored;
    }).map(function (a) { return a.name; });
}

function isArgument(input) {
    return /^\s*\/(add|remove|ignore)\s+[\w.-]*$/i.test(input) || /^\s*\/archive\s+d[\w]*$/i.test(input);
}

// Suggestions for the "/word" or command argument being typed at the end of the input.
function completions(input, names, agents) {
    // "/archive " alone means the selected task, so "done" is only suggested once it is being typed.
    var arg = /^\s*\/(add|remove|ignore)\s+([\w.-]*)$/i.exec(input) || /^\s*\/(archive)\s+(d\w*)$/i.exec(input);
    var typed, pool;
    if (arg) {
        typed = arg[2].toLowerCase();
        pool = argumentChoices(arg[1].toLowerCase(), agents || []);
    } else {
        var m = /(^|\s)\/([\w.-]*)$/.exec(input);
        if (!m) return [];
        var atStart = input.slice(0, m.index + m[1].length).trim() === "";
        typed = m[2].toLowerCase();
        pool = atStart ? names.concat(COMMANDS) : names.concat(["all"]);
    }
    var found = pool.filter(function (n) { return n.indexOf(typed) === 0; });
    return found.length === 1 && found[0] === typed ? [] : found;
}

function typedWord(input) {
    return /[\w.-]*$/.exec(input)[0].toLowerCase();
}

// Enter completes a half-typed word; once it is a whole name, Enter sends.
function enterCompletes(input, found) {
    return found.length > 0 && found.indexOf(typedWord(input)) < 0;
}

function complete(input, choice) {
    if (isArgument(input)) return input.replace(/[\w.-]*$/, choice);
    var done = input.replace(/\/[\w.-]*$/, "/" + choice);
    return done.trim() === "/" + choice ? done + " " : done;
}

// The plan /approve refers to: the newest one in the thread on screen, "" if there is none.
function shownPlan(thread) {
    for (var i = thread.length - 1; i >= 0; i--) if (thread[i].plan) return thread[i].plan;
    return "";
}
