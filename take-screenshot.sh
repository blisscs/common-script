#!/usr/bin/env bash

DIR="$HOME/Pictures/Screenshots"
mkdir -p "$DIR"

FILE="$DIR/screenshot-$(date +"%Y-%m-%d_%H-%M-%S").png"

grimshot savecopy area "$FILE"
notify-send "Screenshot saved" "$FILE"