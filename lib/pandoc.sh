# Pandoc step of ~/dot/install.sh and ~/dot/uninstall.sh. Sourced, never run.
#
# pandoc_install links every ~/dot/config/pandoc/filters/*.lua into the filters
# folder of Pandoc's user data directory, so a filter runs by name from any
# folder: pandoc main.md --lua-filter=transclude.lua
# A file there that is not a link is left alone and named; a link to somewhere
# else is repointed.
# pandoc_uninstall removes the links that point into ~/dot, then the filters
# folder and the data directory when they are left empty.
# Both print what they do, and write only when the caller set apply=1.
# Env: HOME, XDG_DATA_HOME (default ~/.local/share).
# Files: $XDG_DATA_HOME/pandoc/filters. Pandoc reads ~/.pandoc instead when
# that exists and $XDG_DATA_HOME/pandoc does not, so the links go there then.

pandoc_src="$HOME/dot/config/pandoc/filters"

# The filters folder of the data directory Pandoc reads on this system.
pandoc_filters() {
	data="${XDG_DATA_HOME:-$HOME/.local/share}/pandoc"
	[ ! -d "$data" ] && [ -d "$HOME/.pandoc" ] && data="$HOME/.pandoc"
	printf '%s\n' "$data/filters"
}

pandoc_install() {
	dest=$(pandoc_filters)
	for filter in "$pandoc_src"/*.lua; do
		[ -e "$filter" ] || continue
		link="$dest/$(basename "$filter")"
		if [ -L "$link" ] && [ "$(readlink "$link")" = "$filter" ]; then
			printf 'ok      %s\n' "$link"
		elif [ -e "$link" ] && [ ! -L "$link" ]; then
			printf 'skip    %s (a file, not a link; left alone)\n' "$link"
		else
			printf 'link    %s -> %s\n' "$link" "$filter"
			[ "$apply" = 1 ] || continue
			mkdir -p "$dest"
			ln -sfn "$filter" "$link"
		fi
	done
}

pandoc_uninstall() {
	dest=$(pandoc_filters)
	for link in "$dest"/*.lua; do
		[ -L "$link" ] || continue
		case "$(readlink "$link")" in
			"$pandoc_src"/*) ;;
			*) continue ;;
		esac
		printf 'unlink  %s\n' "$link"
		[ "$apply" = 1 ] || continue
		rm -f "$link"
	done
	[ "$apply" = 1 ] || return 0
	rmdir "$dest" "$(dirname "$dest")" 2>/dev/null || true
}
