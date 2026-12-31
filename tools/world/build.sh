#!/bin/sh
# Пересобрать все растения леса:  tools/world/build.sh
# Нужны Node и генератор TreeGen (что и откуда — DOCS/Мир/Лицензии.md). Другое место: DRIVE2LIVE_TOOLS=<папка> tools/world/build.sh
set -e
here=$(cd "$(dirname "$0")" && pwd)
tools=${DRIVE2LIVE_TOOLS:-$HOME/.local/share/drive2live-tools}
game="$here/../../godot"
raw=$(mktemp -d)
trap 'rm -rf "$raw"' EXIT
ls "$here"/recipes/*.json | tr '\n' '\0' | xargs -0 -P 6 -I{} "$tools/node/bin/node" "$here/build_plants.mjs" "$tools/lib/node_modules" "$raw" 1024 {}
godot --headless --path "$game" -s res://world/nature/tools/pack_plants.gd -- "$raw"
# Всегда potato, какая бы графика ни была выбрана: в ultra цвета на снимке светлее
godot --path "$game" --rendering-method gl_compatibility --resolution 320x240 res://world/nature/tools/bake_far.tscn
