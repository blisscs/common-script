#!/usr/bin/env bash

DIR="$HOME/Pictures/Screenshots"
mkdir -p "$DIR"

FILE="$DIR/screenshot-$(date +"%Y-%m-%d_%H-%M-%S").png"

GEOM=$(slurp)
if [ -n "$GEOM" ]; then
    grim -g "$GEOM" "$FILE" && sleep 0.5 && notify-send "Screenshot saved" "$FILE"
fi