#!/usr/bin/env bash

# 1. Inspect PipeWire via pw-dump to find sink-inputs in 'running' state
active_app=$(pw-dump 2>/dev/null | jq -r '
    .[] | select(.info.props["media.class"] == "Stream/Output/Audio" and .info.state == "running") 
    | .info.props["application.name"] // .info.props["media.name"] // empty
' | head -n 1)

# 2. If a running audio stream was found, match it to an available MPRIS player
if [ -n "$active_app" ]; then
    matched_player=$(playerctl -l 2>/dev/null | grep -i "${active_app}" | head -n 1)
    if [ -n "$matched_player" ]; then
        echo "$matched_player"
        exit 0
    fi
fi

# 3. Fallback: Query playerctl for whichever player is in 'Playing' state
playing_player=$(playerctl -l 2>/dev/null | while read -r p; do
    status=$(playerctl -p "$p" status 2>/dev/null)
    if [ "$status" = "Playing" ]; then
        echo "$p"
        break
    fi
done)

if [ -n "$playing_player" ]; then
    echo "$playing_player"
    exit 0
fi

# 4. Ultimate fallback: default primary playerctl target
playerctl -l 2>/dev/null | head -n 1