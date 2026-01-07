#!/usr/bin/env bash

grim -c - | wl-copy && sleep 0.5 && notify-send "Screen screenshot copied to clipboard"

if grimshot copy screen; then
    notify-send "Screen screenshot copied to clipboard"
fi