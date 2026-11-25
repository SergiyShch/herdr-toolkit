#!/bin/sh
# Installs (or removes) the herdr-toolkit layout and mods into the Herdr app home.
#   scripts/install.sh            install, or update files this script installed before
#   scripts/install.sh --dry-run  show what it would do
#   scripts/install.sh --remove   remove the layout, the mods and the keys it added
# HERDR_APP_HOME picks another app home (default ~/.config/herdr-app).
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
src="$here/toolkit"
dest="${HERDR_APP_HOME:-$HOME/.config/herdr-app}"
mods="toolkit-tabs toolkit-panel toolkit-open-with toolkit-settings toolkit-chrome"
mode=install
case "${1:-}" in
  --dry-run) mode=dry ;;
  --remove|--uninstall) mode=remove ;;
  "") ;;
  *) echo "usage: $0 [--dry-run|--remove]" >&2; exit 2 ;;
esac
[ -d "$dest" ] || { echo "No Herdr app home at $dest" >&2; exit 1; }

run() { if [ "$mode" = dry ]; then echo "would: $*"; else "$@"; fi; }

merge_keys() { # $1 = add | remove
  python3 - "$dest/keys.json" "$src/keys.json" "$1" "$mode" <<'PY'
import json, sys, os
path, ours, action, mode = sys.argv[1:5]
mine = json.load(open(ours))
cur = json.load(open(path)) if os.path.exists(path) else {}
changed = False
for section, keys in mine.items():
    have = cur.setdefault(section, {})
    for k, v in keys.items():
        if action == "add":
            if k in have and have[k] != v:
                print(f"keys.json: {section} {k} is already {have[k]!r}; left as is")
            elif k not in have:
                have[k] = v; changed = True; print(f"keys.json: + {section} {k} -> {v}")
        elif have.get(k) == v:
            del have[k]; changed = True; print(f"keys.json: - {section} {k}")
    if not have: del cur[section]
if changed and mode != "dry":
    tmp = path + ".toolkit-tmp"
    json.dump(cur, open(tmp, "w"), indent=2); os.replace(tmp, path)
PY
}

# Herdr's shipped worktree mod (0.1.15, 0.1.16): Enter in "Open worktree" lands on the filter
# box's submit, which creates a worktree instead of opening the chosen one. Patch it
# in place while the shipped code still has the bug; Herdr restores its own copy on
# every start and update (moving ours to mods/worktree-edited*), so each install reapplies it.
# A second patch lets a new worktree start an agent (agent.worktree, agent.spaces): its
# space.new gets the argv from toolkitAgent(), appended from toolkit/worktree-agent.js.
# Each patch applies on its own, and only while its exact strings are there.
patch_worktree() {
  python3 - "$dest/mods/worktree/main.js" "$mode" "$src/worktree-agent.js" <<'PY'
import os, sys
path, mode, agent_js = sys.argv[1:4]
if not os.path.exists(path): sys.exit(0)
s = open(path).read()
patches = [
    ("Enter in Open worktree", [
        ('    this.input.on("submit", (_e, cx) => this.go(cx));\n',
         '    // The filter box has the keyboard, so its submit is Enter: open the chosen checkout, never create one.\n'
         '    this.input.on("submit", (_e, cx) => (this.opening ? this.open(this.shown()[this.at]) : this.go(cx)));\n'),
        ('  go(cx) {\n    if (this.busy || !this.repo) return;\n',
         '  go(cx) {\n    if (this.busy || !this.repo || this.opening) return;\n'),
    ], ""),
    ("agent in new worktrees", [
        ('import { run, props, closeOverlay, theme, spaces, panes, exec, home, appHome, readTextFile } from "herdr";\n',
         'import { run, props, closeOverlay, theme, spaces, panes, exec, home, appHome, readTextFile, knownAgents } from "herdr";\n'),
        ('    run("space.new", { folder: path, machine: this.on ?? "", tab: p.tab, argv: p.argv });\n',
         '    // herdr-toolkit: with agent.worktree on, the agent starts instead of a shell.\n'
         '    run("space.new", { folder: path, machine: this.on ?? "", tab: p.tab, argv: p.argv ?? await toolkitAgent(p.space, this.repo.main, this.on) });\n'),
    ], open(agent_js).read()),
]
done = []
for name, fixes, tail in patches:
    if all(new in s for _, new in fixes):  # already patched; refresh an appended helper that changed
        at = s.find(tail[:60]) if tail else -1
        if at >= 0 and s[at:] != tail: s = s[:at] + tail; done.append(name + " (updated)")
        continue
    if not all(s.count(old) == 1 for old, _ in fixes):
        print(f"mods/worktree: code changed since Herdr 0.1.16; {name} not patched (check what Herdr changed)")
        continue
    for old, new in fixes: s = s.replace(old, new)
    s += tail
    done.append(name)
if not done: sys.exit(0)
if mode == "dry":
    print("would: patch mods/worktree/main.js (" + ", ".join(done) + ")"); sys.exit(0)
tmp = path + ".toolkit-tmp"
open(tmp, "w").write(s); os.replace(tmp, path)
print("mods/worktree: patched " + ", ".join(done))
PY
}

if [ "$mode" = remove ]; then
  run rm -f "$dest/layouts/toolkit.json" "$dest/toolkit-space-env.zsh"
  for m in $mods; do [ -f "$dest/mods/$m/.herdr-toolkit" ] && run rm -rf "$dest/mods/$m"; done
  merge_keys remove
  echo "Removed. Switch layouts with ctrl-shift-l if Herdr still shows toolkit."
  exit 0
fi

# Never overwrite something this script did not install.
for m in $mods; do
  if [ -d "$dest/mods/$m" ] && [ ! -f "$dest/mods/$m/.herdr-toolkit" ]; then
    echo "mods/$m exists and was not installed by herdr-toolkit; not touching it" >&2; exit 1
  fi
done
if [ -f "$dest/layouts/toolkit.json" ] && ! grep -q '"toolkit-tabs"' "$dest/layouts/toolkit.json"; then
  echo "layouts/toolkit.json exists and is not herdr-toolkit's; not touching it" >&2; exit 1
fi

"$here/scripts/sync-shared.sh"
run cp "$src/layouts/toolkit.json" "$dest/layouts/toolkit.json"
for m in $mods; do
  run mkdir -p "$dest/mods/$m"
  run cp -R "$src/mods/$m/." "$dest/mods/$m/"
  run touch "$dest/mods/$m/.herdr-toolkit"
done
merge_keys add
patch_worktree
# The shell snippet: per-space environment for new terminals (~/.zshrc sources it).
run cp "$src/shell/space-env.zsh" "$dest/toolkit-space-env.zsh"
if [ "$mode" != dry ] && ! grep -qs "toolkit-space-env.zsh" "$HOME/.zshrc"; then
  echo "Per-space gcloud in terminals: add this line at the end of ~/.zshrc:"
  echo "  [[ -r ~/.config/herdr-app/toolkit-space-env.zsh ]] && source ~/.config/herdr-app/toolkit-space-env.zsh"
fi
if [ "$mode" != dry ] && command -v herdr-app >/dev/null 2>&1; then
  for m in $mods; do herdr-app check "$dest/mods/$m"; done
  [ -d "$dest/mods/worktree" ] && herdr-app check "$dest/mods/worktree"
  echo "Installed. Switch to it: herdr-app do layout.switch --name toolkit   (ctrl-shift-l goes back)"
fi
