#!/usr/bin/env bash
# install_all_my_apps_from_repos.sh - build and install every app from ~/repos.
#
# Usage: install_all_my_apps_from_repos.sh [--apply] [--force] [--jobs N] [REPO...]
#   REPO     only these repos (names under ~/repos, or GROUP/NAME for a repo
#            in a plain folder such as my_diary/); default: every repo with
#            an executable install.sh or install.py at its top folder, and
#            every one a level down in a folder of ~/repos that is not a repo
#   --force  rebuild even when the last commit did not change
#   --apply  build and install; without it, a dry run: print each repo and
#            whether it would build, then stop (--list is the same)
#   --jobs N build N repos at once (default 4; each build uses several cores)
#
# For each repo it builds the last commit, never uncommitted edits: a
# git worktree in ~/.cache/install_all_my_apps/src/<repo> is moved to HEAD
# and cleaned (ignored build caches such as target/ and node_modules/ stay),
# then "./install.sh --apply" or "./install.py --apply" runs there. An
# installer does a dry run unless given --apply; with it, it builds and
# installs with no tests and prints one "installed: PATH" line per app
# (rules/macos.md in agent1). An installer with the line "# install-in-place"
# runs in the repo itself instead, uncommitted edits included, for one that
# saves its own path in config. Only the repo's top folder is checked, and the
# file needs its exec bit. A repo with both installers fails: keep one.
# A repo whose HEAD tree matches its last good install is skipped.
#
# Repos build in parallel; each one's lines print together when it ends. An
# installed .app that is running is quit and opened again, so the new build
# is live. A failed repo does not stop the others: the end lists each failure
# with its log. No git hook builds apps; this script is the way.
#
# Files: ~/.cache/install_all_my_apps/{src,logs,state}/<repo>
# Env:   REPOS_DIR overrides ~/repos.
# Exit:  0 all built or skipped, 1 a repo failed, 2 usage error.
set -uo pipefail

usage() { sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; }
case "${1:-}" in
  -h|--help) usage; exit 0 ;;
  help) sed -n '2,/^set /p' "$0" | sed '/^set /d; s/^# \{0,1\}//'; exit 0 ;;
esac

force=0 list=1 jobs=4 names=()
while (($#)); do
  case "$1" in
    --force) force=1 ;;
    --apply) list=0 ;;
    --list) list=1 ;;
    --jobs)
      jobs="${2:-}"; shift
      [[ "$jobs" =~ ^[1-9][0-9]*$ ]] || { echo "install_all_my_apps_from_repos.sh: --jobs needs a whole number above 0" >&2; exit 2; } ;;
    -*) echo "install_all_my_apps_from_repos.sh: unknown option $1" >&2; usage >&2; exit 2 ;;
    *) names+=("$1") ;;
  esac
  shift
done

repos_dir="${REPOS_DIR:-$HOME/repos}"
home="$HOME/.cache/install_all_my_apps"
mkdir -p "$home/src" "$home/logs" "$home/state"
run="$(mktemp -d "$home/run.XXXXXX")"   # one result file per repo
trap 'rm -rf "$run"' EXIT

# True if the repo has an install.sh or install.py at its top folder, with
# or without the exec bit, so a missing exec bit is reported, not hidden.
has_installer_file() { [ -f "$1/install.sh" ] || [ -f "$1/install.py" ]; }

# The repo's installer: install.sh or install.py, executable, at its top
# folder. Prints "both" when it has both, nothing when it has neither.
installer() {
  local sh=0 py=0
  [ -f "$1/install.sh" ] && [ -x "$1/install.sh" ] && sh=1
  [ -f "$1/install.py" ] && [ -x "$1/install.py" ] && py=1
  if ((sh && py)); then echo both
  elif ((sh)); then echo install.sh
  elif ((py)); then echo install.py
  fi
}

if ((${#names[@]} == 0)); then
  for d in "$repos_dir"/*/; do
    d="${d%/}"
    if [ -d "$d/.git" ]; then
      has_installer_file "$d" && names+=("$(basename "$d")")
    else
      # A plain folder of repos, such as my_diary/: look one level down.
      for e in "$d"/*/; do
        e="${e%/}"
        [ -d "$e/.git" ] && has_installer_file "$e" && names+=("$(basename "$d")/$(basename "$e")")
      done
    fi
  done
fi

# Quit an app given its bundle path and wait for it to go; true if it ran.
quit_app() {
  local app=$1 exe="$1/Contents/MacOS/"
  pgrep -f "^$exe" >/dev/null || return 1
  osascript -e "tell application \"$app\" to quit" >/dev/null 2>&1
  for _ in $(seq 1 20); do pgrep -f "^$exe" >/dev/null || return 0; sleep 0.5; done
  echo "  $app did not quit; reopen it by hand"
  return 0
}

# Fill SRC's submodule folders with the files at its commit's pointers, taken
# with git archive from the repo's own checked-out submodule. No submodule
# clone happens (git's clone of a submodule inside a worktree fails), so no
# network, and a broken URL in .gitmodules does not matter. Files only: the
# build gets them, not the submodule's history.
submodules() {
  local repo=$1 src=$2 key path sha
  [ -f "$src/.gitmodules" ] || return 0
  while read -r key path; do
    sha=$(git -C "$src" ls-tree HEAD -- "$path" | awk '$2 == "commit" {print $3}')
    [ -n "$sha" ] || continue
    rm -rf "${src:?}/$path" && mkdir -p "$src/$path"
    git -C "$repo/$path" archive "$sha" | tar -x -C "$src/$path" || {
      echo "submodule $path: commit $sha is not in $repo/$path; run git submodule update there"
      return 1
    }
  done < <(git -C "$src" config -f .gitmodules --get-regexp '^submodule\..*\.path$')
}

# A name as one file name: my_diary/diet_tracker -> my_diary__diet_tracker.
key() { printf '%s' "${1//\//__}"; }

# Build and install one repo. Prints its lines to stdout; writes built,
# failed or skipped to $run/<key>.
one() {
  local name=$1 k inst
  k=$(key "$1")
  inst=$(installer "$repos_dir/$1")
  local repo="$repos_dir/$1" src="$home/src/$k" log="$home/logs/$k.log" tree head
  head=$(git -C "$repo" rev-parse HEAD)
  tree=$(git -C "$repo" rev-parse 'HEAD^{tree}')
  echo "$name: building ${head:0:7} (log: $log)"
  if grep -qx '# install-in-place' "$repo/$inst"; then
    src=$repo
    : >"$log"
  else
  {
    if [ ! -e "$src/.git" ]; then
      rm -rf "$src"
      git -C "$repo" worktree prune
      git -C "$repo" worktree add --detach "$src" HEAD
    fi
    # Recursion is off: submodules (lib/ in the my_diary apps) are filled in
    # by submodules() below.
    git -C "$src" -c submodule.recurse=false checkout --detach --force "$head" &&
      git -C "$src" -c submodule.recurse=false clean -ffd &&
      submodules "$repo" "$src"
  } >"$log" 2>&1 || { echo "  could not prepare the clean copy"; echo failed >"$run/$k"; return; }
  fi

  local prep
  prep=$(wc -l <"$log")
  if ! (cd "$src" && "./$inst" --apply) >>"$log" 2>&1; then
    echo "  FAILED: ./$inst"; tail -n +"$((prep + 1))" "$log" | tail -n 5 | sed 's/^/    /'
    echo failed >"$run/$k"; return
  fi
  echo "$tree" >"$home/state/$k.tree"
  echo built >"$run/$k"
  while IFS= read -r app; do
    echo "  installed $app"
    if [[ "$app" == *.app ]] && quit_app "$app"; then
      open "$app" && echo "  reopened $(basename "$app")"
    fi
  done < <(sed -n 's/^installed: //p' "$log")
}

todo=()
for name in "${names[@]}"; do
  k=$(key "$name")
  repo="$repos_dir/$name"
  inst=$(installer "$repo")
  if [ -z "$inst" ] && [ -d "$repo/.git" ] && has_installer_file "$repo"; then
    for f in install.sh install.py; do
      [ -f "$repo/$f" ] && echo "$name: $f is not executable, skipped (chmod +x $f)"
    done
    echo skipped >"$run/$k"; continue
  fi
  if [ -z "$inst" ] || [ ! -d "$repo/.git" ]; then
    echo "$name: no executable install.sh or install.py, skipped"; echo skipped >"$run/$k"; continue
  fi
  if [ "$inst" = both ]; then
    echo "$name: FAILED: has both install.sh and install.py; keep one" | tee "$home/logs/$k.log" >&2
    echo failed >"$run/$k"; continue
  fi
  if ! tree=$(git -C "$repo" rev-parse 'HEAD^{tree}' 2>/dev/null); then
    echo "$name: no commit, skipped"; echo skipped >"$run/$k"; continue
  fi
  if ((force == 0)) && [ "$tree" = "$(cat "$home/state/$k.tree" 2>/dev/null)" ]; then
    echo "$name: up to date"; echo skipped >"$run/$k"; continue
  fi
  if ((list)); then echo "$name: would build $(git -C "$repo" rev-parse --short HEAD)"; continue; fi
  todo+=("$name")
done
if ((list)); then
  echo
  echo "dry run: nothing built. Run with --apply to build and install."
  exit 0
fi

# Run up to $jobs at once; each job's output is held and printed whole.
running=0
for name in "${todo[@]}"; do
  if ((running >= jobs)); then wait -n; ((running--)); fi
  ( out=$(one "$name" 2>&1); printf '%s\n' "$out" ) &
  ((running++))
done
wait

built=() skipped=() failed=()
for f in "$run"/*; do
  [ -e "$f" ] || continue
  b=$(basename "$f")
  case "$(cat "$f")" in
    built) built+=("${b//__//}") ;;
    failed) failed+=("${b//__//}") ;;
    *) skipped+=("${b//__//}") ;;
  esac
done
echo
echo "built ${#built[@]}, up to date or skipped ${#skipped[@]}, failed ${#failed[@]}"
for f in "${failed[@]}"; do echo "  failed: $f ($home/logs/$(key "$f").log)"; done
((${#failed[@]} == 0))
