# playwright-cli step of ~/dot/install.sh and ~/dot/uninstall.sh. Sourced, never run.
#
# playwright_install copies config/playwright/cli.config.json to ~/.playwright/,
# the settings playwright-cli reads for every session. It loads effects.js from
# ~/dot/config/playwright, which draws each action in a visible browser window.
# playwright_uninstall removes that copy. A config file that differs from ours is
# left alone and named.
# Both print what they do, and write only when the caller set apply=1.
# File: ~/.playwright/cli.config.json

playwright_src="$HOME/dot/config/playwright/cli.config.json"
playwright_dst="$HOME/.playwright/cli.config.json"

playwright_install() {
	if [ -f "$playwright_dst" ]; then
		if cmp -s "$playwright_src" "$playwright_dst"; then
			printf 'ok      %s\n' "$playwright_dst"
		else
			printf 'skip    %s differs; compare it with %s\n' "$playwright_dst" "$playwright_src"
		fi
		return 0
	fi
	printf 'create  %s\n' "$playwright_dst"
	[ "$apply" = 1 ] || return 0
	mkdir -p "$(dirname "$playwright_dst")"
	cp "$playwright_src" "$playwright_dst"
}

playwright_uninstall() {
	if [ ! -f "$playwright_dst" ] || ! cmp -s "$playwright_src" "$playwright_dst"; then
		printf 'ok      no playwright-cli config of ours installed\n'
		return 0
	fi
	printf 'remove  %s\n' "$playwright_dst"
	[ "$apply" = 1 ] || return 0
	rm -f "$playwright_dst"
	rmdir "$(dirname "$playwright_dst")" 2>/dev/null || true
}
