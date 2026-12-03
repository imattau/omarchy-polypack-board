import { existsSync, readFileSync } from "node:fs";
import assert from "node:assert/strict";
import test from "node:test";

// Mirrors the load-time checks documented for omarchy-shell's PluginRegistry (schemaVersion, required
// fields, id rules, relative entry points, no "omarchy." prefix for third-party plugins).
const root = new URL("../", import.meta.url);
const manifest = JSON.parse(readFileSync(new URL("manifest.json", root), "utf8"));

test("required fields", () => {
  assert.equal(manifest.schemaVersion, 1);
  for (const key of ["id", "name", "version", "kinds", "entryPoints"]) assert.notEqual(manifest[key], undefined, key);
  assert.ok(Array.isArray(manifest.kinds) && manifest.kinds.length > 0);
});

test("third-party id rules", () => {
  assert.ok(!manifest.id.startsWith("omarchy."), "omarchy.* ids are reserved for first-party plugins");
  assert.ok(!/[\/\x00-\x1f]|\.\./.test(manifest.id));
  assert.ok(!["", ".", "__proto__", "constructor", "prototype"].includes(manifest.id));
});

test("entry points are safe relative paths that exist", () => {
  for (const [kind, path] of Object.entries(manifest.entryPoints)) {
    assert.ok(!path.startsWith("/") && !path.includes("..") && !path.includes("\\") && !/[\x00-\x1f]/.test(path), `${kind}: ${path}`);
    assert.ok(existsSync(new URL(path, root)), `${path} exists`);
  }
  assert.ok(manifest.kinds.every(k => k === "overlay" ? "overlay" in manifest.entryPoints : true));
});

test("QML imports its logic module", () => {
  const qml = readFileSync(new URL("Board.qml", root), "utf8");
  assert.match(qml, /import "BoardLogic.js" as Logic/);
  assert.ok(existsSync(new URL("BoardLogic.js", root)));
});
