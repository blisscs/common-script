#!/usr/bin/env bash

DIR="$HOME/Pictures/Screenshots"
mkdir -p "$DIR"

FILE="$DIR/screen-screenshot-$(date +"%Y-%m-%d_%H-%M-%S").png"

grim -c "$FILE" && sleep 0.5 && notify-send "Screen screenshot saved" "$FILE"

DIR="$HOME/Pictures/Screenshots"
mkdir -p "$DIR"

FILE="$DIR/screen-screenshot-$(date +"%Y-%m-%d_%H-%M-%S").png"

if grimshot save screen "$FILE"; then
    notify-send "Screen screenshot saved" "$FILE"
fi