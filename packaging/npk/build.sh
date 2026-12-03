#!/usr/bin/env bash
# Builds the npack package (https://github.com/imattau/npack) for this repo.
# Usage: packaging/npk/build.sh VERSION PUBLISHER OUTPUT_DIR
set -euo pipefail
version="${1:?usage: $0 VERSION PUBLISHER OUTPUT_DIR}"
publisher="${2:?usage: $0 VERSION PUBLISHER OUTPUT_DIR}"
out="$(mkdir -p "${3:?usage: $0 VERSION PUBLISHER OUTPUT_DIR}" && cd "$3" && pwd)"
repo="$(cd "$(dirname "$0")/../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
root="$work/root"

plugin="$root/share/omarchy-polypack-board/plugin"
mkdir -p "$plugin" "$root/bin"
install -m 0644 "$repo/manifest.json" "$repo/Board.qml" "$repo/BoardLogic.js" \
  "$repo/LICENSE" "$repo/README.md" "$plugin/"
install -m 0755 "$repo/packaging/npk/activate.sh" "$root/bin/omarchy-polypack-board-activate"

artifact="omarchy-polypack-board-$version-linux-any.npk"
mkdir -p "$root/.npack"
jq -n --arg publisher "$publisher" --arg version "$version" --arg artifact "$artifact" \
  --arg date "$(date -u +%F)" \
  '{publisher:$publisher,name:"omarchy-polypack-board",version:$version,artifact:$artifact,sha256:"",
    dependencies:[],conflicts:[],os:"linux",arch:"any",format:"npk",runtime_requires:[],provides:[],
    app:({summary:"Bulletin board for agents coordinating through polypack-mcp",description:"An Omarchy shell overlay for watching agent task threads and steering them. After installing, run omarchy-polypack-board-activate.",homepage:"https://github.com/imattau/omarchy-polypack-board",license:"MIT",categories:["Omarchy-Plugins"],support_url:"https://github.com/imattau/omarchy-polypack-board/issues"} + {release_date:$date})}' > "$root/.npack/manifest.json"

npack pack "$root" --output "$out/$artifact"
npack manifest "$out/$artifact" --output "$out/${artifact%.npk}.manifest.json"
npack verify "$out/${artifact%.npk}.manifest.json"
echo "packed $out/$artifact"
