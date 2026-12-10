#!/usr/bin/env bash
# install_all_my_apps_from_repos.sh - build and install every app from ~/repos.
#
# A wrapper: the program is Go, in ~/dot/go/install_apps. go build compiles
# it on first use and keeps the compiled parts in Go's cache, so later starts
# take about a second. Needs only Go (brew install go, in packages/macos.sh).
# Run with -h for short help, help for long help.
set -euo pipefail

src="$(cd "$(dirname "$0")/.." && pwd -P)/go/install_apps"
command -v go >/dev/null || {
  echo "install_all_my_apps_from_repos.sh: go is missing; run: brew install go" >&2
  exit 1
}
# -h, --help and help print the Go program's help and build nothing here.
case "${1:-}" in
  -h|--help|help) exec go run -C "$src" . "$1" ;;
esac
bin="${XDG_CACHE_HOME:-$HOME/.cache}/install_all_my_apps/install_apps"
go build -C "$src" -o "$bin" .
exec "$bin" "$@"
