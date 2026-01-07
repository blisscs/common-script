#!/usr/bin/env bash

GEOM=$(slurp)
if [ -n "$GEOM" ]; then
    grim -g "$GEOM" - | wl-copy && sleep 0.5 && notify-send "Screenshot copied to clipboard"
fi