#!/usr/bin/env bash

DIR="$HOME/Pictures/Screenshots"
mkdir -p "$DIR"

FILE="$DIR/screenshot-$(date +"%Y-%m-%d_%H-%M-%S").png"

MODE="${1:-region}"

case "$MODE" in
    region)
        GEOM=$(slurp) || exit 1
        grim -g "$GEOM" "$FILE"
        ;;
    window)
        GEOM=$(hyprctl activewindow -j | jq -r '"\(.at[0]),\(.at[1]) \(.size[0])x\(.size[1])"')
        grim -g "$GEOM" "$FILE"
        ;;
    full)
        grim "$FILE"
        ;;
    *)
        echo "Usage: $0 [region|window|full]" >&2
        exit 1
        ;;
esac

wl-copy < "$FILE"
notify-send "Screenshot saved" "$FILE"
