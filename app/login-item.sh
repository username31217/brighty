#!/bin/zsh
# Start the Brighty menu bar item now and at every login, or stop and remove it.
# Usage: app/login-item.sh install | remove
set -euo pipefail

LABEL=local.brighty.menubar
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
APP="${0:A:h}/build/Brighty.app"
DOMAIN="gui/$(id -u)"

case "${1:-}" in
  install)
    [[ -x "$APP/Contents/MacOS/Brighty" ]] || { echo "Build the app first: app/build.sh" >&2; exit 1; }
    mkdir -p "${PLIST:h}"
    cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>$LABEL</string>
	<key>ProgramArguments</key>
	<array>
		<string>$APP/Contents/MacOS/Brighty</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>LimitLoadToSessionType</key>
	<string>Aqua</string>
</dict>
</plist>
EOF
    launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
    launchctl bootstrap "$DOMAIN" "$PLIST"
    echo "Brighty menu bar item started and will start at login."
    ;;
  remove)
    launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
    rm -f "$PLIST"
    echo "Brighty menu bar item stopped and removed from login."
    ;;
  *)
    echo "Usage: ${0:t} install | remove" >&2
    exit 64
    ;;
esac
