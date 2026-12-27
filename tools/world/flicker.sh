#!/bin/sh
# Насколько рябит лес:  tools/world/flicker.sh <папка для кадров> [best] [msaa=0..3] [scale=1.5]
# Число — средняя разница кадра с серединой соседних, когда камера сдвигается на четверть точки (0 — не рябит вовсе). Нужен ffmpeg.
# Рядом кладёт карты ряби <место>_map.png: чем светлее, тем сильнее мерцает.
set -e
here=$(cd "$(dirname "$0")" && pwd)
out=$1
[ -n "$ONLY_COUNT" ] || godot --path "$here/../../godot" res://world/nature/tools/flicker.tscn -- "$out" shake $2 $3 | grep -i error || true
# Кадр против среднего двух соседних: плавное движение краёв при этом вычитается, остаётся само мерцание
odd="format=gray,split[a][b];[a]tmix=frames=3:weights=1 0 1,trim=start_frame=2,setpts=N/25/TB[c];[b]trim=start_frame=1,setpts=N/25/TB[d];[c][d]blend=all_mode=difference:shortest=1"
for spot in wheel climb end; do
	(
		n=$(ffmpeg -loglevel error -i "$out/${spot}_%02d.jpg" -vf "$odd,signalstats,metadata=print:key=lavfi.signalstats.YAVG:file=-" -f null - | grep YAVG | cut -d= -f2 | awk '{s+=$1;n++} END {printf "%.2f", s/n}')
		ffmpeg -y -loglevel error -i "$out/${spot}_%02d.jpg" -vf "$odd,tmix=frames=12,lut=y=val*8,select=eq(n\,12)" -frames:v 1 "$out/${spot}_map.png"
		echo "рябь $spot: $n"
	) &
done
wait
