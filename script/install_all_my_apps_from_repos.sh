#!/usr/bin/env bash
# install_all_my_apps_from_repos.sh - build and install every app from ~/repos.
#
# Usage: install_all_my_apps_from_repos.sh [--force] [--list] [REPO...]
#   REPO     only these repos (names under ~/repos); default: every repo
#            with an executable install.sh
#   --force  rebuild even when the last commit did not change
#   --list   print each repo and whether it would build, then stop
#
# For each repo it builds the last commit, never uncommitted edits: a
# git worktree in ~/.cache/install_all_my_apps/src/<repo> is moved to HEAD
# and cleaned (ignored build caches such as target/ and node_modules/ stay),
# then ./install.sh runs there. install.sh builds and installs with no tests
# and prints one "installed: PATH" line per app (rules/macos.md in agent1).
# A repo whose HEAD tree matches its last good install is skipped.
#
# An installed .app that is running is quit and opened again, so the new
# build is live. A failed repo does not stop the others: the end lists each
# failure with its log. No git hook builds apps; this script is the way.
#
# Files: ~/.cache/install_all_my_apps/{src,logs,state}/<repo>
# Env:   REPOS_DIR overrides ~/repos.
# Exit:  0 all built or skipped, 1 a repo failed, 2 usage error.
set -uo pipefail

usage() { sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; }
case "${1:-}" in
  -h|--help) usage; exit 0 ;;
  help) sed -n '2,/^set /p' "$0" | sed '/^set /d; s/^# \{0,1\}//'; exit 0 ;;
esac

force=0 list=0 names=()
while (($#)); do
  case "$1" in
    --force) force=1 ;;
    --list) list=1 ;;
    -*) echo "install_all_my_apps_from_repos.sh: unknown option $1" >&2; usage >&2; exit 2 ;;
    *) names+=("$1") ;;
  esac
  shift
done

repos_dir="${REPOS_DIR:-$HOME/repos}"
home="$HOME/.cache/install_all_my_apps"
mkdir -p "$home/src" "$home/logs" "$home/state"

if ((${#names[@]} == 0)); then
  for d in "$repos_dir"/*/; do
    d="${d%/}"
    [ -d "$d/.git" ] && [ -x "$d/install.sh" ] && names+=("$(basename "$d")")
  done
fi

# Quit an app given its bundle path, wait for it to go, then report if it ran.
quit_app() {
  local app=$1 exe
  exe="$app/Contents/MacOS/"
  pgrep -f "^$exe" >/dev/null || return 1
  osascript -e "tell application \"$app\" to quit" >/dev/null 2>&1
  for _ in $(seq 1 20); do pgrep -f "^$exe" >/dev/null || return 0; sleep 0.5; done
  echo "  $app did not quit; reopen it by hand" >&2
  return 0
}

built=() skipped=() failed=()
for name in "${names[@]}"; do
  repo="$repos_dir/$name"
  if [ ! -x "$repo/install.sh" ] || [ ! -d "$repo/.git" ]; then
    echo "$name: no executable install.sh, skipped"
    skipped+=("$name"); continue
  fi
  tree=$(git -C "$repo" rev-parse 'HEAD^{tree}' 2>/dev/null) || { echo "$name: no commit, skipped"; skipped+=("$name"); continue; }
  last=$(cat "$home/state/$name.tree" 2>/dev/null || true)
  if ((force == 0)) && [ "$tree" = "$last" ]; then
    ((list)) && echo "$name: up to date" || echo "$name: up to date"
    skipped+=("$name"); continue
  fi
  if ((list)); then echo "$name: would build $(git -C "$repo" rev-parse --short HEAD)"; continue; fi

  src="$home/src/$name" log="$home/logs/$name.log"
  echo "$name: building $(git -C "$repo" rev-parse --short HEAD) (log: $log)"
  {
    if [ ! -e "$src/.git" ]; then
      rm -rf "$src"
      git -C "$repo" worktree prune
      git -C "$repo" worktree add --detach "$src" HEAD
    fi
    git -C "$src" checkout --detach --force "$(git -C "$repo" rev-parse HEAD)" &&
      git -C "$src" clean -fd
  } >"$log" 2>&1 || { echo "  could not prepare the clean copy"; failed+=("$name"); continue; }

  if ! (cd "$src" && ./install.sh) >>"$log" 2>&1; then
    echo "  FAILED:"; tail -n 5 "$log" | sed 's/^/    /'
    failed+=("$name"); continue
  fi
  echo "$tree" >"$home/state/$name.tree"
  built+=("$name")
  while IFS= read -r app; do
    echo "  installed $app"
    if [[ "$app" == *.app ]] && quit_app "$app"; then
      open "$app" && echo "  reopened $(basename "$app")"
    fi
  done < <(sed -n 's/^installed: //p' "$log")
done

((list)) && exit 0
echo
echo "built ${#built[@]}, up to date or skipped ${#skipped[@]}, failed ${#failed[@]}"
for f in "${failed[@]}"; do echo "  failed: $f ($home/logs/$f.log)"; done
((${#failed[@]} == 0))
