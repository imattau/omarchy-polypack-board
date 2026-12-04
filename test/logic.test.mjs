import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
import test from "node:test";

// QML's ".pragma library" line is not valid JS; strip it and evaluate the rest.
const src = readFileSync(new URL("../BoardLogic.js", import.meta.url), "utf8").replace(/^\.pragma library\n/, "");
const L = new Function(`${src}; return { threadRows, readFrom, richText, entryTitle, sortTasks, rowTitle, subCount, visibleTasks, toggleFold, reveal, relTime, taskTitle, leaseLeft, threadEntry, parseInput, needsConfirm, argv,
  commandArgv, askProgress, entryKey, confirmPrompt, allowedInArchive, nextSort, activityLine, currentStep, agentOffer, agentSummary, activityText, pasteInput, parseJson, settingArgv, agentArgv, agentState, agentActions, confirmText, step, insertPaste, bytes, diskParts, sizeSummary, contextRows, mergeArgv, listedAgents, nextProject, mentionable, completions, complete, enterCompletes, shownPlan, COMMANDS, editInput, statusRank, skillArgv, skillChangeId, skillConfirmText, skillReports, skillsWaiting, sortSkills, skillSummary, skillWhen, proposalTitle, tuningTitle, modelChoices, modelsNote, addProjectArgv, addedMessage, folderTitle, servedProjects, projectNotes, skillParts, partReports, partOpen, partTitle, partText, proposalText, inUseText, reportTitle };`)();

const task = (status, priority, createdAt, extra = {}) => ({ id: `${status}${createdAt}`, createdAt, content: "[task] x",
  metadata: { status, priority, ...extra } });

test("blank and first-message titles", () => {
  assert.equal(L.taskTitle({ content: "[task] x", metadata: { draft: true } }), "New task");
  assert.equal(L.taskTitle({ content: "[task] x", metadata: { title: "fix sync" } }), "fix sync");
});

test("tasks sort by status, then priority, then age", () => {
  const sorted = L.sortTasks([task("done", 0, 1), task("open", 1, 5), task("claimed", 0, 9), task("open", 3, 7), task("open", 3, 2)]);
  assert.deepEqual(sorted.map(t => t.id), ["claimed9", "open2", "open7", "open5", "done1"]);
});

test("relative time and lease text", () => {
  assert.equal(L.relTime(100, 90), "10s");
  assert.equal(L.relTime(10000, 100), "2h");
  assert.equal(L.leaseLeft(100, task("claimed", 0, 1, { lease_until: 220 })), "lease 2m");
  assert.equal(L.leaseLeft(300, task("claimed", 0, 1, { lease_until: 220 })), "lease expired");
  assert.equal(L.leaseLeft(100, task("open", 0, 1)), "");
});

test("plain text steers the selected task; needs a selection", () => {
  assert.deepEqual(L.parseInput("  use backoff ", true), { type: "steer", text: "use backoff" });
  assert.equal(L.parseInput("use backoff", false).type, "error");
  assert.equal(L.parseInput("   ", true).type, "none");
});

test("slash commands", () => {
  assert.deepEqual(L.parseInput("/new add retry to sync", false), { type: "new", text: "add retry to sync" });
  assert.deepEqual(L.parseInput("/new", false), { type: "new", text: "" });
  assert.deepEqual(L.commandArgv("b", "p", L.parseInput("/new", false), "").slice(-1), ["new"]);
  assert.deepEqual(L.parseInput("/pause", true), { type: "control", action: "pause" });
  assert.deepEqual(L.parseInput("/Cancel", true), { type: "control", action: "cancel" });
  assert.equal(L.parseInput("/cancel", false).type, "error");
  assert.deepEqual(L.parseInput("/approve", true), { type: "approve" });
  assert.deepEqual(L.parseInput("/kill", false), { type: "kill" });
  assert.equal(L.parseInput("/nonsense", true).type, "error");
});

test("destructive commands need confirmation", () => {
  for (const [input, expected] of [["/cancel", true], ["/kill", true], ["/pause", false], ["/unkill", false], ["hello", false]]) {
    assert.equal(L.needsConfirm(L.parseInput(input, true)), expected, input);
  }
});

test("argv keeps hostile text as a single argument", () => {
  const hostile = "x; rm -rf ~ $(whoami) `id` \"q\"";
  const cmd = L.parseInput(hostile, true);
  assert.deepEqual(L.commandArgv("polypack-board", "demo", cmd, "tid"),
    ["polypack-board", "--project", "demo", "--json", "steer", "tid", hostile]);
  assert.deepEqual(L.commandArgv("pb", "demo", { type: "control", action: "pause" }, "tid"),
    ["pb", "--project", "demo", "--json", "pause", "tid"]);
  assert.equal(L.commandArgv("pb", "demo", { type: "none" }, "tid"), null);
});

test("thread entries mark unverified human notes", () => {
  const ok = L.threadEntry({ content: "[steer] go", verified: true, metadata: { kind: "steer", author: "human" }, createdAt: 1 });
  assert.deepEqual([ok.badge, ok.text, ok.who], ["you", "go", "human"]);
  const bad = L.threadEntry({ content: "[steer] go", verified: false, metadata: { kind: "steer", author: "human" }, createdAt: 1 });
  assert.equal(bad.badge, "UNVERIFIED");
  const reply = L.threadEntry({ content: "done", metadata: { kind: "result", agent: "claude" }, createdAt: 1 });
  assert.deepEqual([reply.badge, reply.who], ["", "claude"]);
});

test("project cycling and JSON fallback", () => {
  assert.equal(L.nextProject(["a", "b", "c"], "c", 1), "a");
  assert.equal(L.nextProject(["a", "b", "c"], "a", -1), "c");
  assert.equal(L.nextProject([], "default", 1), "default");
  assert.deepEqual(L.parseJson("not json", []), []);
});

test("input editing", () => {
  assert.equal(L.editInput("ab", "c", "c", false), "abc");
  assert.equal(L.editInput("abc", "backspace", "", false), "ab");
  assert.equal(L.editInput("abc def", "w", "", true), "abc");
  assert.equal(L.editInput("abc", "u", "", true), "");
  assert.equal(L.editInput("abc", "left", "", false), null);
  assert.equal(L.editInput("abc", "x", "\u007f", false), null);
});

test("agent commands: add needs confirmation, names are validated", () => {
  const add = L.parseInput("/add OpenCode", false);
  assert.deepEqual(add, { type: "agent", action: "add", name: "opencode" });
  assert.equal(L.needsConfirm(add), true);
  assert.equal(L.needsConfirm(L.parseInput("/ignore agy", false)), false);
  assert.equal(L.parseInput("/add --help", false).type, "error");
  assert.deepEqual(L.commandArgv("b", "p", add, ""), ["b", "--project", "p", "--json", "agents", "add", "opencode"]);
});

test("offer banner names only offered agents", () => {
  assert.equal(L.agentOffer([{ name: "claude", offer: false }]), "");
  assert.match(L.agentOffer([{ name: "agy", offer: true }]), /\/add agy/);
});

test("activity keeps the latest lines", () => {
  assert.equal(L.activityText(["a", "b", "c"], 2), "b\nc");
  assert.equal(L.activityText(null, 2), "");
});

test("paste stays on one line and drops control characters", () => {
  assert.equal(L.pasteInput("", "  one\r\ntwo\tthree\n"), "one two three");
  assert.equal(L.pasteInput("/new ", "fix\u001b[31m\u202e it"), "/new fix[31m it");
  assert.equal(L.pasteInput("", "x".repeat(9000)).length, 4000);
});

test("settings commands and confirmations", () => {
  assert.deepEqual(L.parseInput("/settings", false), { type: "settings" });
  assert.deepEqual(L.settingArgv("b", "p", "max_concurrent", 3).slice(-3), ["settings", "max_concurrent", "3"]);
  const pi = { name: "pi", installed: true, supported: true, unguarded: true };
  assert.deepEqual(L.agentActions(pi), ["add"]);
  assert.match(L.confirmText("add", "", pi), /NO permission prompts/);
  assert.equal(L.agentArgv("b", "p", "add", pi).at(-1), "--no-permission-prompts");
  assert.equal(L.agentArgv("b", "p", "add", { name: "amp" }).at(-1), "amp");
  assert.match(L.confirmText("librarian", "on"), /WITHOUT/);
  assert.equal(L.confirmText("max_concurrent", 3), "");
  assert.deepEqual(L.agentActions({ supported: false, installed: true }), []);
  assert.equal(L.step(8, 1, 1, 8), 8);
});

test("pasting goes in at the cursor and stays one line", () => {
  assert.deepEqual(L.insertPaste("ab", 1, 1, "x\ny"), { text: "ax yb", cursor: 4 });
  assert.equal(L.insertPaste("abc", 0, 3, "z").text, "z");
  assert.equal(L.insertPaste("a".repeat(3999), 0, 0, "bbbb").text.length, 4000);
});

test("settings list only agents Omarchy reports", () => {
  assert.deepEqual(L.listedAgents([{ name: "a", listed: true }, { name: "b", listed: false }]).map(a => a.name), ["a"]);
});

test("a message naming an enabled agent becomes a task for it", () => {
  const names = L.mentionable([{ name: "claude", enabled: true }, { name: "amp", enabled: false }]);
  assert.deepEqual(names, ["claude"]);
  const ask = { type: "ask", agent: "claude", text: "hello" };
  for (const input of ["hello /claude", "/claude hello", "/Claude hello", "/new hello /claude"])
    assert.deepEqual(L.parseInput(input, true, names), ask, input);
  assert.deepEqual(L.commandArgv("b", "p", { ...ask, text: "-x" }, "").slice(-5), ["new", "--agent", "claude", "--", "-x"]);
  assert.equal(L.parseInput("/claude", true, names).type, "error");
  assert.equal(L.parseInput("look in /tmp", true, names).type, "steer");
  assert.equal(L.parseInput("hello /amp", true, names).type, "steer");
  assert.equal(L.parseInput("/add /claude", true, names).type, "error");
});

test("autocomplete offers agents, and commands only at the start", () => {
  const names = ["claude", "codex"];
  assert.deepEqual(L.completions("hello /c", names), ["claude", "codex"]);
  assert.deepEqual(L.completions("/c", names), ["claude", "codex", "cancel"]);
  assert.deepEqual(L.completions("hello /claude", names), []);
  assert.deepEqual(L.completions("see http://x", names), []);
  assert.deepEqual(L.completions("plain", names), []);
  assert.equal(L.complete("hello /cl", "claude"), "hello /claude");
  assert.equal(L.complete("/co", "codex"), "/codex ");
});

test("enter completes a half-typed name and sends a whole one", () => {
  const names = ["claude", "codex"];
  const enter = input => L.enterCompletes(input, L.completions(input, names));
  assert.equal(enter("/cl"), true);
  assert.equal(enter("hello /c"), true);
  assert.equal(enter("hello /claude"), false);
  assert.equal(enter("/kill"), false);
  assert.equal(enter("hello"), false);
});

test("every command can be completed with enter, then sent", () => {
  for (const name of L.COMMANDS) {
    const partial = "/" + name.slice(0, -1);
    const found = L.completions(partial, [], []);
    if (L.COMMANDS.includes(partial.slice(1))) continue;
    assert.ok(found.includes(name), partial);
    assert.equal(L.enterCompletes(partial, found), true, partial);
    const done = L.complete(partial, name);
    assert.equal(done, "/" + name + " ");
    if (!["add", "remove", "ignore"].includes(name)) assert.deepEqual(L.completions(done, [], []), [], name);
  }
});

test("agent arguments of add, remove and ignore complete", () => {
  const agents = [{ name: "claude", enabled: true, listed: true, supported: true },
    { name: "hermes", listed: true, supported: true }, { name: "pi", listed: true, supported: true, unguarded: true }];
  assert.deepEqual(L.completions("/add ", [], agents), ["hermes"]);
  assert.deepEqual(L.completions("/remove cl", [], agents), ["claude"]);
  assert.deepEqual(L.completions("/ignore h", [], agents), ["hermes"]);
  assert.equal(L.enterCompletes("/add her", ["hermes"]), true);
  assert.equal(L.complete("/add her", "hermes"), "/add hermes");
  assert.deepEqual(L.completions("/add hermes", [], agents), []);
});

test("a plan is shown from its steps and approved by id and revision", () => {
  const entry = L.threadEntry({ id: "p", revision: 2, content: "harmless", createdAt: 1,
    metadata: { kind: "plan", steps: ["a", "b"] } });
  assert.equal(entry.text, "1. a\n\n2. b");
  assert.equal(L.shownPlan([entry]), "p:2");
  assert.equal(L.shownPlan([]), "");
  assert.deepEqual(L.commandArgv("b", "p", { type: "approve", plan: "p:2" }, "t").slice(-4), ["approve", "t", "--plan", "p:2"]);
});

test("agent output folds into one line", () => {
  const busy = { metadata: { status: "claimed" } };
  assert.equal(L.activityLine(busy, "", false, 0), "▸ Thinking.  ");
  assert.equal(L.activityLine(busy, "> shell: ls\nsome words\n> read: a.py\nmore", false, 2), "▸ Thinking...  read: a.py");
  assert.equal(L.activityLine(busy, "> read: /home/x/lib/board/core.py", false, 2), "▸ Thinking...  read: …/board/core.py");
  assert.equal(L.activityLine({ metadata: { status: "done" } }, "x", true, 0), "▾ Activity");
  assert.equal(L.activityLine({ metadata: { status: "done" } }, "", false, 0), "");
  assert.equal(L.activityLine(null, "", false, 0), "");
});

test("tasks sort by creation, update and last work", () => {
  const a = { ...task("done", 0, 1, { claimed_at: 50 }), activeAt: 60 };
  const b = { ...task("open", 0, 3), activeAt: 4 };
  const c = { ...task("claimed", 0, 2, { claimed_at: 10 }), activeAt: 90 };
  const ids = (mode) => L.sortTasks([a, b, c], mode).map((t) => t.createdAt);
  assert.deepEqual(ids("status"), [2, 3, 1]);
  assert.deepEqual(ids("created"), [3, 2, 1]);
  assert.deepEqual(ids("updated"), [2, 1, 3]);
  assert.deepEqual(ids("worked"), [2, 1, 3]);
  assert.equal(L.nextSort("worked"), "status");
});

test("archiving asks first and deletes nothing", () => {
  const one = L.parseInput("/archive", true), all = L.parseInput("/archive done", false);
  assert.ok(L.needsConfirm(one) && L.needsConfirm(all));
  assert.deepEqual(L.commandArgv("b", "p", one, "t1").slice(-2), ["archive", "t1"]);
  assert.deepEqual(L.commandArgv("b", "p", all, "t1").slice(-3), ["archive", "--older-than", "0"]);
  assert.equal(L.parseInput("/archive", false).type, "error");
  assert.deepEqual(L.completions("/archive ", [], []), []);
  assert.equal(L.complete("/archive do", L.completions("/archive do", [], [])[0]), "/archive done");
});

test("the archive only allows restoring", () => {
  assert.deepEqual(L.commandArgv("b", "p", L.parseInput("/restore", true), "t1").slice(-2), ["restore", "t1"]);
  assert.equal(L.parseInput("/archived", false).type, "archived");
  for (const type of ["steer", "new", "ask", "control", "approve", "archive", "kill"]) assert.ok(!L.allowedInArchive(type));
  assert.ok(L.allowedInArchive("restore"));
});

test("copy state is per message, and archive confirms by button", () => {
  assert.notEqual(L.entryKey({ createdAt: 1, kind: "reply", who: "a" }), L.entryKey({ createdAt: 1, kind: "reply", who: "b" }));
  assert.match(L.confirmPrompt({ type: "archive" }), /^Click Confirm/);
  assert.match(L.confirmPrompt({ type: "archive", name: "done" }), /^Press Enter/);
});

test("lifting the launch limit asks first", () => {
  assert.match(L.confirmText("launch_limit", "off"), /NO cap/);
  assert.equal(L.confirmText("launch_limit", "on"), "");
});

test("/all asks every agent and shows who is outstanding", () => {
  for (const input of ["/all what next?", "what next? /all"])
    assert.deepEqual(L.parseInput(input, false, ["claude"]), { type: "all", text: "what next?" });
  assert.equal(L.parseInput("/all", false, []).type, "error");
  assert.deepEqual(L.commandArgv("b", "p", { type: "all", text: "-x" }, "").slice(-4), ["new", "--all", "--", "-x"]);
  const parent = { id: "p", metadata: { status: "blocked", ask_all: true, children: ["a", "b", "s"], summary: "s" } };
  const kids = [{ id: "a", metadata: { status: "done", agent: "claude" } }, { id: "b", metadata: { status: "open", agent: "agy" } }];
  assert.equal(L.askProgress(parent, kids), "1/2 answered · waiting: agy");
  assert.ok(!L.allowedInArchive("all"));
});

test("sub-tasks sit under their parent in its order", () => {
  const t = (id, status, createdAt, extra = {}) => ({ id, createdAt, content: "[task] " + id, metadata: { status, ...extra } });
  const list = [
    t("lone", "open", 1),
    t("b", "open", 4, { parent: "p", title: "summary: q" }),
    t("a", "claimed", 5, { parent: "p", title: "claude: q" }),
    t("p", "blocked", 3, { ask_all: true, children: ["a", "b"] }),
    t("orphan", "done", 2, { parent: "gone" }),
  ];
  const sorted = L.sortTasks(list, "status");
  assert.deepEqual([...sorted.map((x) => x.id)], ["p", "a", "b", "lone", "orphan"]);
  assert.deepEqual([...sorted.map((x) => x.depth)], [0, 1, 1, 0, 0]);
  assert.equal(L.rowTitle(sorted[1], sorted), "claude");
});

test("folding a task hides its sub-tasks until one is wanted", () => {
  const t = (id, extra = {}) => ({ id, createdAt: 1, content: "[task] x", metadata: { status: "open", ...extra } });
  const all = L.sortTasks([t("p", { children: ["a"] }), t("a", { parent: "p" }), t("q")], "status");
  assert.equal(L.subCount(all[0], all), 1);
  const folded = L.toggleFold([], "p");
  assert.deepEqual([...L.visibleTasks(all, folded).map((x) => x.id)], ["p", "q"]);
  assert.deepEqual([...L.reveal(folded, all, "a")], []);
  assert.deepEqual([...L.reveal(folded, all, "q")], ["p"]);
  assert.deepEqual([...L.toggleFold(folded, "p")], []);
});

test("an agent's notes fold away from what it hands over", () => {
  const e = (kind, agent, text = "x", createdAt = 1) => L.threadEntry({ content: text, createdAt, metadata: { kind, agent } });
  const thread = [e("task"), e("reply", "dispatcher", "[routing] a"), e("reply", "a", "looking", 2), e("result", "a", "done", 3)];
  const folded = L.threadRows(thread, []);
  assert.deepEqual([...folded.map((r) => r.kind)], ["task", "notes", "result"]);
  assert.equal(folded[1].count, 2);
  assert.equal(L.threadRows(thread, [folded[1].key]).length, 5);
  assert.equal(L.readFrom(folded), 2);
  const chat = L.threadRows([e("task"), e("reply", "a", "here it is")], []);
  assert.deepEqual([...chat.map((r) => r.kind)], ["task", "reply"]);
  assert.equal(L.entryTitle(e("reply", "dispatcher", "Summary of the answers: y")), "Summary");
});

test("formatting never turns an agent's text into links, images or markup", () => {
  const html = L.richText('## Head\n<img src="http://x">\n[a](http://y) ![b](http://z)\n- **bold** `<c>`\n```\n<a href=q>\n```');
  assert.ok(!/<(img|a)\b/.test(html));
  assert.match(html, /<b>Head<\/b>/);
  assert.match(html, /<b>bold<\/b> <code>&lt;c&gt;<\/code>/);
  assert.match(L.richText("1. Step 1 of 2 - look. Do (a) this; (b) that"), /<b>1\. Step 1 of 2 - look<\/b>.*\(b\) that/);
});

test("memory size is summed, split and capped", () => {
  assert.equal(L.bytes(512), "512 B");
  assert.equal(L.bytes(2.5 * 1024 * 1024), "2.5 MB");
  const storage = { snapshot: 1024, history: 3072, other: 0, model: 5 };
  assert.deepEqual(L.diskParts(storage).map(p => [p.label, p.share]), [["Memories", 0.25], ["Change history", 0.75]]);
  assert.equal(L.sizeSummary(storage, { total: 1, contexts: {} }), "1 memory · 4.0 KB of data");
  const rows = L.contextRows({ total: 10, contexts: { a: 1, b: 6, c: 2, d: 1 } }, 3);
  assert.deepEqual(rows.map(r => [r.name, r.count]), [["b", 6], ["c", 2], ["2 other contexts", 2]]);
  assert.deepEqual(L.mergeArgv("bin", "p", "merge_dismiss", "id:2").slice(-3), ["merges", "dismiss", "id:2"]);
});

test("skills screen: order, summaries and commands", () => {
  const skill = (name, extra = {}) => ({ name, context: "omarchy/demo/skills", project: "demo", current: null,
    history: [], pending: [], comments: [], ...extra });
  const current = { id: "v1", version: 1, when: "releasing" };
  const quiet = skill("a-quiet", { current, history: [current] });
  const waiting = skill("z-new", { pending: [{ id: "p", revision: 0, when: "w", agent: "codex", improves: null }] });
  const reported = skill("m-bad", { current, history: [current], comments: [{ type: "problem" }, { type: "worked" }] });
  assert.deepEqual(L.sortSkills([quiet, reported, waiting]).map(s => s.name), ["z-new", "m-bad", "a-quiet"]);
  assert.equal(L.skillsWaiting([quiet, waiting]), 1);
  assert.equal(L.skillSummary(reported), "demo · version 1 · 1 report · worked 1 time");
  assert.equal(L.skillWhen(waiting), "Use when: w");
  assert.deepEqual(L.skillArgv("pb", "default", quiet, "reply", "c1", "-x; rm"),
    ["pb", "--project", "demo", "--json", "skills", "reply", "c1", "--text=-x; rm"]);
  assert.deepEqual(L.skillArgv("pb", "default", skill("g", { project: null }), "retire", "", undefined),
    ["pb", "--project", "default", "--json", "skills", "retire", "g"]);
  for (const action of ["approve", "dismiss", "retire", "global", "fix"]) assert.notEqual(L.skillConfirmText(action, quiet), "");
  assert.equal(L.skillConfirmText("reply", quiet), "");
  assert.deepEqual(L.parseInput("/skills", false, []), { type: "skills" });
});

test("model and effort: titles and narrowing the model list", () => {
  assert.equal(L.tuningTitle({ name: "codex", model: "", effort: "high", efforts: ["high"] }), "Codex: default model, high effort");
  assert.equal(L.tuningTitle({ name: "opencode", model: "a/b", effort: "", efforts: [] }), "Opencode: a/b");
  const lists = { x: Array.from({ length: 30 }, (_, i) => "m" + i), y: [] };
  assert.equal(L.modelChoices(lists, "x", "m1", "m1").length, 24);
  assert.deepEqual(L.modelChoices(lists, "x", "M29", ""), ["m29"]);
  assert.equal(L.modelsNote(lists, "x", "", ""), "6 more: type to narrow");
  assert.match(L.modelsNote(lists, "y", "", ""), /type a name/);
  assert.match(L.modelsNote({}, "y", "", ""), /Asking/);
});

test("new project: arguments, listing and warnings", () => {
  assert.deepEqual(L.addProjectArgv("pb", "default", "/h/x y", "-n", true),
    ["pb", "--project", "default", "--json", "projects", "add", "/h/x y", "--name=-n", "--copy"]);
  assert.deepEqual(L.servedProjects({ b: "/b", a: "/a" }).map((p) => p.name), ["a", "b"]);
  assert.match(L.projectNotes(["hermes"], true), /Hermes is not held/);
  assert.doesNotMatch(L.projectNotes([], false), /Hermes|push/);
});

test("skill sections: what starts open, what each says, and an older server", () => {
  const part = { title: "Tag", text: "tag", status: "changed", diff: "+tag", usedBy: ["hotfix"] };
  const reports = [{ section: "Tag" }, { section: null }];
  assert.equal(L.partTitle(part, reports), "Tag · changed · also used by hotfix · 1 report");
  assert.equal(L.partText(part), "+tag");
  assert.equal(L.partOpen(part), true);
  assert.equal(L.partOpen({ ...part, status: "same" }), false);
  assert.equal(L.partOpen({ title: "x", text: null }), true);
  assert.equal(L.partTitle({ title: "x", text: null }, []), "x · MISSING OR ALTERED");
  const review = { overview: "", removed: ["Push"], reordered: true };
  assert.equal(L.proposalText({ parts: [part], review, changes: "all" }),
    "Overview unchanged.\n\nSections removed: Push\n\nSections reordered.");
  assert.equal(L.proposalText({ changes: "all" }), "all");
  assert.equal(L.inUseText({ content: "all", steps: "s" }), "all");
  assert.equal(L.inUseText({ content: "all", steps: "s", parts: [part] }), "s");
  assert.equal(L.reportTitle({ type: "problem", agent: "codex", date: "d", section: "Tag" }), "problem · codex · d · about “Tag”");
});
