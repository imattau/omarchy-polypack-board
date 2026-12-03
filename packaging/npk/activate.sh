#!/usr/bin/env bash
# Copies the installed plugin into Omarchy's plugin directory and enables it.
set -euo pipefail
id="imattau.polypack-board"
src="$(dirname "$(readlink -f "$0")")/../share/omarchy-polypack-board/plugin"
plugins="${HOME:?HOME is not set}/.config/omarchy/plugins"
target="$plugins/$id"
command -v omarchy >/dev/null || { echo "omarchy is not on PATH" >&2; exit 1; }
if [[ -e "$target" || -L "$target" ]]; then
  [[ "${1:-}" == "--force" ]] || { echo "$target already exists; pass --force to replace it" >&2; exit 1; }
fi
mkdir -p "$plugins"
stage="$(mktemp -d "$plugins/.npack-activate.XXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
cp -a "$src/." "$stage/"
omarchy plugin validate "$stage"
rm -rf -- "$target"
mv -- "$stage" "$target"
trap - EXIT
omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
omarchy plugin enable "$id"
echo "Activated $id."
