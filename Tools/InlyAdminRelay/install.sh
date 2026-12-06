#!/bin/bash
# Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
# Builds the relay and installs the binary to ~/.local/bin. Pass --load to also install and start the LaunchAgent.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
mkdir -p ~/.local/bin
cp .build/release/InlyAdminRelay ~/.local/bin/inlyadmin-relay
echo "Installed ~/.local/bin/inlyadmin-relay"
# The local web app (pub-sync-web), served only on this Mac and Ry's own network.
WEB="$HOME/Library/Application Support/InlyAdminRelay/web"
mkdir -p "$WEB"
rsync -a --delete --exclude '.DS_Store' Web/ "$WEB/"
echo "Installed the web app to $WEB"
if [[ "${1:-}" == "--load" ]]; then
  cp com.inly.adminrelay.plist ~/Library/LaunchAgents/
  launchctl bootstrap "gui/$(id -u)" ~/Library/LaunchAgents/com.inly.adminrelay.plist
  echo "LaunchAgent loaded. Stop it with: launchctl bootout gui/$(id -u)/com.inly.adminrelay"
fi
