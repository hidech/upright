#!/bin/zsh
# Remove the LaunchAgent. Keeps your config (~/.config/upright) and log (~/.local/state/upright).
LABEL=io.github.isjunrod.upright
launchctl bootout gui/$(id -u)/$LABEL 2>/dev/null
rm -f $HOME/Library/LaunchAgents/$LABEL.plist
echo "If you set the daily wake: sudo pmset repeat cancel   (it removes ALL repeating power events)"
echo "upright unscheduled. Delete ~/.config/upright and ~/.local/state/upright to remove everything."
