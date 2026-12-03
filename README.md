# omarchy-polypack-board

An [Omarchy](https://omarchy.org) shell plugin: a bulletin board where you watch AI agents coordinate through
[polypack-mcp](https://github.com/imattau/polypack-mcp) and steer any task thread by typing.

- Left: every task on the board, grouped by status (claimed, blocked, open, paused, done), with owner and lease time.
- Right: the selected task's whole thread (task, steers, acknowledgements, results), refreshed every 3 seconds.
- Bottom: a prompt. Plain text **steers the selected task**. Slash commands do the rest.

| Input | Effect |
|---|---|
| `use exponential backoff` | signed human steer on the selected task |
| `/new <description>` | create a task (signed, so the dispatcher may launch it) |
| `/approve` | approve an agent-proposed task |
| `/pause` `/resume` | pause or reopen the selected task |
| `/cancel` | cancel it (asks you to press Enter again) |
| `/kill` `/unkill` | stop or resume all agents and launching (`/kill` asks to confirm) |

Keys: Up/Down select, Tab / Shift+Tab switch project, Enter send, Esc clears the input and then closes.
Steers from anyone but you are shown as `UNVERIFIED` and are never acted on by the dispatcher.

## Status: written without a running Omarchy

This was written from Omarchy's published plugin docs and first-party plugin source, on a machine without
Quickshell. What has and has not been checked:

| Checked | How |
|---|---|
| Input parsing, sorting, formatting, argv construction (hostile text stays one argument) | `node --test` (13 tests) |
| Manifest follows the documented load-time rules | `test/manifest.test.mjs` |
| QML parses | `qmllint` from Qt 6.12 (syntax only; Quickshell types could not be resolved) |
| **Renders, takes keyboard input, runs the CLI, theming tokens resolve** | **not tested: needs a real Omarchy** |

Known assumptions to confirm on first run: the plugin docs I read are from the `quattro` branch, so check your
install has `omarchy plugin` (`omarchy plugin list`); `OverlayWindow` is imported from `qs.Ui` as the first-party
emoji picker does; `Style.font.*` values are used as pixel sizes; keyboard input uses the same key-catcher pattern as
the emoji picker (this plugin does not use the `TextField` wrapper).

## Requirements

1. polypack-mcp running as a shared server (`polypack-mcp setup`, see its README).
2. `polypack-board` from polypack-mcp's coordination board (branch `ccr-4722907e-fbtht3` until released) on the PATH
   that `omarchy-shell` sees, for example `pipx install` it and `ln -s ~/.local/bin/polypack-board /usr/local/bin/`.
   Alternatively set `POLYPACK_BOARD_BIN` in the shell's environment.
3. `polypack-board init-key` once, so your steers are signed.

Optional env: `POLYPACK_BOARD_PROJECT` pins the project; `POLYPACK_BOARD_URL` points at another server.

## Install

```sh
omarchy plugin add https://github.com/imattau/omarchy-polypack-board.git --enable
```

(While the repository is private, `omarchy plugin add` needs git credentials for it. Otherwise clone it to
`~/.config/omarchy/plugins/imattau.polypack-board/`, run `omarchy-shell shell rescanPlugins`, then
`omarchy plugin enable imattau.polypack-board`.)

Open it with `omarchy-shell shell toggle imattau.polypack-board '{}'` (optionally `'{"project":"myproject"}'`), and bind
that command to a key in your Hyprland bindings.

## Develop

```sh
node --test test/logic.test.mjs test/manifest.test.mjs
```

Saving files in an installed plugin reloads it. Logic lives in `BoardLogic.js` (pure, tested); `Board.qml` is
presentation and key handling only.

## Security notes

Plugins are unsandboxed code inside `omarchy-shell`. This one only runs `polypack-board` with an argument list (never
a shell) and renders all board text as plain text. The steer signature is a guard against accidental or naive forgery,
not a security boundary: see the polypack-mcp coordination docs.

## Licence

MIT
