# Default apps step of ~/dot/install.sh. Sourced, never run.
#
# default_apps_install makes Firefox the app that opens SVG files on macOS.
# macOS ships no command for this, so it asks Launch Services through a short
# Swift program (NSWorkspace); swift comes with the Xcode command line tools.
# Skipped, with a line saying why, off macOS, without swift, or without Firefox.
# macOS may ask in a dialog whether to change the app: say yes, or the step fails.
# There is no uninstall: the app that was the default before is not recorded.
# Prints what it does, and writes only when the caller set apply=1.
# Files: none; the choice is stored by Launch Services.

default_apps_firefox=/Applications/Firefox.app

# default_apps_swift get|set: prints the app that opens SVG; set changes it first.
default_apps_swift() {
	swift - "$1" "$default_apps_firefox" <<'EOF'
import AppKit
import UniformTypeIdentifiers
let ws = NSWorkspace.shared
if CommandLine.arguments[1] == "set" {
    let sem = DispatchSemaphore(value: 0)
    var failed = false
    ws.setDefaultApplication(at: URL(fileURLWithPath: CommandLine.arguments[2]),
                             toOpen: UTType.svg) { err in
        failed = err != nil
        sem.signal()
    }
    if sem.wait(timeout: .now() + 20) == .timedOut || failed { exit(1) }
}
print(ws.urlForApplication(toOpen: UTType.svg)?.path ?? "none")
EOF
}

default_apps_install() {
	if [ "$(uname -s)" != Darwin ]; then printf 'skip    not macOS\n'; return 0; fi
	if ! command -v swift > /dev/null; then printf 'skip    swift not found\n'; return 0; fi
	if [ ! -d "$default_apps_firefox" ]; then
		printf 'skip    %s not installed\n' "$default_apps_firefox"
		return 0
	fi
	now=$(default_apps_swift get)
	if [ "$now" = "$default_apps_firefox" ]; then
		printf 'ok      SVG opens with %s\n' "$now"
		return 0
	fi
	printf 'update  SVG opens with %s -> %s\n' "$now" "$default_apps_firefox"
	[ "$apply" = 1 ] || return 0
	if ! default_apps_swift set > /dev/null; then
		printf 'failed  macOS refused the change; a prompt may have been cancelled\n' >&2
		return 1
	fi
}
