# Caps Lock step of ~/dot/install.sh and uninstall.sh. Sourced, never run.
#
# caps_lock_install maps Caps Lock to F14 on macOS, so Caps Lock starts
# Dictate (agent1's scripts/dictate_app) on keyboards with no F14 key. hidutil
# sets the mapping, and macOS forgets it on restart, so a LaunchAgent runs the
# same hidutil call at every login. caps_lock_uninstall removes the agent and
# clears the mapping. Skipped off macOS.
# Prints what it does, and writes only when the caller set apply=1.
# Files: ~/Library/LaunchAgents/local.dot.caps-lock-f14.plist

caps_lock_label=local.dot.caps-lock-f14
caps_lock_plist="$HOME/Library/LaunchAgents/$caps_lock_label.plist"
# HID usage codes: 0x700000039 is Caps Lock, 0x700000069 is F14.
caps_lock_map='{"UserKeyMapping":[{"HIDKeyboardModifierMappingSrc":0x700000039,"HIDKeyboardModifierMappingDst":0x700000069}]}'

caps_lock_body() {
	cat <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key><string>$caps_lock_label</string>
	<key>ProgramArguments</key>
	<array>
		<string>/usr/bin/hidutil</string>
		<string>property</string>
		<string>--set</string>
		<string>$caps_lock_map</string>
	</array>
	<key>RunAtLoad</key><true/>
</dict>
</plist>
PLIST
}

caps_lock_install() {
	if [ "$(uname -s)" != Darwin ]; then printf 'skip    not macOS\n'; return 0; fi
	if [ -f "$caps_lock_plist" ] && [ "$(caps_lock_body)" = "$(cat "$caps_lock_plist")" ]; then
		printf 'ok      Caps Lock is F14 (%s)\n' "$caps_lock_plist"
		return 0
	fi
	printf 'update  Caps Lock -> F14, at every login (%s)\n' "$caps_lock_plist"
	[ "$apply" = 1 ] || return 0
	mkdir -p "$(dirname "$caps_lock_plist")"
	caps_lock_body >| "$caps_lock_plist"
	/usr/bin/hidutil property --set "$caps_lock_map" > /dev/null
}

caps_lock_uninstall() {
	if [ "$(uname -s)" != Darwin ] || [ ! -f "$caps_lock_plist" ]; then
		printf 'ok      no Caps Lock mapping installed\n'
		return 0
	fi
	printf 'remove  %s, and clear the Caps Lock mapping\n' "$caps_lock_plist"
	[ "$apply" = 1 ] || return 0
	rm -f "$caps_lock_plist"
	/usr/bin/hidutil property --set '{"UserKeyMapping":[]}' > /dev/null
}
