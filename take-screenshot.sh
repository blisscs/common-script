#!/usr/bin/env bash

DIR="$HOME/Pictures/Screenshots"
mkdir -p "$DIR"

FILE="$DIR/screenshot-$(date +"%Y-%m-%d_%H-%M-%S").png"

if grimshot savecopy area "$FILE"; then
    notify-send "Screenshot saved" "$FILE"
fi