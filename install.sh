#!/usr/bin/env bash
# Usage: install.sh [-a|--apply] [-f|--force] [-p|--packages] [-h|--help|help]
# Install this machine's setup from ~/dot. Dry-run by default.
# Options: -a, --apply make the changes; -f, --force rebuild the Racket Markdown docs
# even when present; -p, --packages also install system packages; -h, --help short
# help; help long help.
# Example: install.sh --apply
#
# The primary installer; uninstall.sh undoes it. Steps, in order:
#   1. Ghostty   point Ghostty at config/config.ghostty (lib/ghostty.sh)
#   2. repos     every install.py under ~/repos, sorted; hidden, build and
#                dependency folders, agent1, agent2 and odysseus skipped. AI agent
#                harness setup is not done here: run ~/repos/agent1/install.py
#                and ~/repos/agent2/install.py yourself.
#   3. Racket    Markdown docs in ~/.local/share/doc/racket (lib/racket_docs.sh);
#                skipped when present, unless --force, or when raco is missing
#   4. Pandoc    link config/pandoc/filters/*.lua into Pandoc's user data
#                directory, so --lua-filter=NAME.lua works (lib/pandoc.sh)
#   5. packages  only with --packages: packages/macos.sh or packages/ubuntu.sh, then
#                config/vim/plugin/install_vim_plugins.sh. These have no dry run,
#                so a dry run only names them. They need a network, and sudo.
#   6. defaults  on macOS, Firefox opens SVG files (lib/default_apps.sh);
#                skipped until Firefox is installed. Not undone by uninstall.sh.
#   7. Caps Lock on macOS, Caps Lock acts as F14, set again at every login by
#                a LaunchAgent (lib/caps_lock.sh)
#   8. Playwright  playwright-cli draws each action in a visible browser window:
#                config/playwright/cli.config.json goes to ~/.playwright
#                (lib/playwright.sh)
# A dry run runs every step without --apply and prints its plan; an installer
# that never mentions --apply has no dry run, so it is only named. Each installer
# runs from its own folder with no keyboard input, so one that asks a question
# fails instead of waiting. The first failure stops the run.
# Env: HOME, XDG_CONFIG_HOME (Ghostty, default ~/.config), XDG_DATA_HOME (Racket
# docs and Pandoc filters, default ~/.local/share),.
# Exit: 0 done. 2 unknown argument. Otherwise the failing step's status.

set -PCeuo pipefail
IFS=$'\n\t'

dot=$(cd "$(dirname "$0")" && pwd -P)
apply=0
force=0
packages=0
while [ "$#" -ne 0 ]; do
	case "$1" in
		-h|--help) sed -n '2,/^#$/s/^# \{0,1\}//p' "$0"; exit 0 ;;
		help) sed -n '2,/^[^#]/s/^# \{0,1\}//p' "$0"; exit 0 ;;
		-a|--apply) apply=1 ;;
		-f|--force) force=1 ;;
		-p|--packages) packages=1 ;;
		*) printf 'Unknown argument: %s\ninstall.sh -h\n' "$1" >&2; exit 2 ;;
	esac
	shift
done

flags=()
[ "$apply" = 1 ] && flags=(--apply)
[ "$apply" = 1 ] || printf 'dry run: nothing will change; pass --apply to write\n'

step() { printf '\n== %s\n' "$1"; }

# Runs installer $1 from its own folder: its shebang when executable, else python3.
# A dry run only names one that never mentions --apply: it would make its changes.
run() {
	if [ "$apply" = 0 ] && ! grep -qF -- --apply "$1"; then
		printf 'would run %s (it has no dry run)\n' "$1"
	elif [ -x "$1" ]; then
		(cd "$(dirname "$1")" && "$1" ${flags[@]+"${flags[@]}"} < /dev/null)
	else
		(cd "$(dirname "$1")" && python3 "$1" ${flags[@]+"${flags[@]}"} < /dev/null)
	fi
}

# Every install.py under ~/repos except agent1's and agent2's, one per line, sorted.
repo_installers() {
	[ -d "$HOME/repos" ] || return 0
	find "$HOME/repos" \
		\( -name '.*' -o -name node_modules -o -name target -o -name dist -o -name build \
		-o -name vendor -o -name __pycache__ -o -name venv -o -name site-packages \
		-o -name odysseus \) -prune \
		-o -type f -name install.py -print \
		| grep -vxF -e "$HOME/repos/agent1/install.py" -e "$HOME/repos/agent2/install.py" \
		| LC_ALL=C sort || true
}

step "Ghostty"
# shellcheck source=lib/ghostty.sh
. "$dot/lib/ghostty.sh"
ghostty_install

for installer in $(repo_installers); do
	step "~${installer#"$HOME"}"
	run "$installer"
done

step "Racket Markdown docs"
# shellcheck source=lib/racket_docs.sh
. "$dot/lib/racket_docs.sh"
racket_docs_install

step "Pandoc filters"
# shellcheck source=lib/pandoc.sh
. "$dot/lib/pandoc.sh"
pandoc_install

if [ "$packages" = 1 ]; then
	case "$(uname -s)" in
		Darwin) pkg="$dot/packages/macos.sh" ;;
		*) pkg="$dot/packages/ubuntu.sh" ;;
	esac
	vim="$dot/config/vim/plugin/install_vim_plugins.sh"
	step "packages: ${pkg#"$dot/"}"
	if [ "$apply" = 1 ]; then bash "$pkg"; else printf 'would run %s\n' "$pkg"; fi
	step "vim plugins: ${vim#"$dot/"}"
	if [ "$apply" = 1 ]; then bash "$vim"; else printf 'would run %s\n' "$vim"; fi
fi

step "Default apps"
# shellcheck source=lib/default_apps.sh
. "$dot/lib/default_apps.sh"
default_apps_install

step "Caps Lock"
# shellcheck source=lib/caps_lock.sh
. "$dot/lib/caps_lock.sh"
caps_lock_install

step "Playwright"
# shellcheck source=lib/playwright.sh
. "$dot/lib/playwright.sh"
playwright_install

if [ "$apply" = 1 ]; then
	printf '\ninstall done\n'
else
	printf '\ndry run done; run install.sh --apply to write\n'
fi
