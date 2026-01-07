#!/usr/bin/env bash

DIR="$HOME/Pictures/Screenshots"
mkdir -p "$DIR"

FILE="$DIR/window-screenshot-$(date +"%Y-%m-%d_%H-%M-%S").png"

# Get list of all windows
mapfile -t options < <(hyprctl clients -j | jq -r '.[] | select(.mapped == true) | "\(.workspace.name): \(.title) (\(.address))"')

echo "Select a window:"
select opt in "${options[@]}"; do
    if [ -n "$opt" ]; then
        SELECTED=$(echo "$opt" | awk -F'(' '{print $NF}' | tr -d ')')
        TITLE=$(echo "$opt" | awk -F': ' '{print $2}' | sed 's/ (.*//')
        break
    else
        echo "Invalid option. Try again."
    fi
done

if [ -n "$SELECTED" ]; then
    # Get workspace of selected window
    WS_ID=$(hyprctl clients -j | jq -r ".[] | select(.address == \"$SELECTED\") | .workspace.id")
    ORIGINAL_WS=$(hyprctl activeworkspace -j | jq -r .id)

    if [ "$WS_ID" != "$ORIGINAL_WS" ]; then
        hyprctl dispatch workspace $WS_ID
        sleep 0.5
    fi
    hyprctl dispatch focuswindow title:"$TITLE"
    sleep 0.5

    # Debug: Check active window
    echo "Attempting to focus: $TITLE"
    echo "Active window title: $(hyprctl activewindow -j | jq -r .title)"

    # Capture the active window
    ACTIVE_GEOM=$(hyprctl activewindow -j | jq -r '(.at[0] | tostring) + "," + (.at[1] | tostring) + " " + (.size[0] | tostring) + "x" + (.size[1] | tostring)')
    grim -g "$ACTIVE_GEOM" "$FILE" && sleep 0.5 && notify-send "Window screenshot saved" "$FILE"

    # Switch back if needed
    if [ "$WS_ID" != "$ORIGINAL_WS" ]; then
        hyprctl dispatch workspace $ORIGINAL_WS
    fi
fi