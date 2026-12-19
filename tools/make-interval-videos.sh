#!/bin/bash
# 練習用の幕間動画のサンプルを作る (practice/samples/interval-video/ に出力する)。
#
#   tools/make-interval-videos.sh <太字の日本語フォント (.ttf / .otf)>
#
# 例: Noto Sans JP の Bold (OFL)。npm の @expo-google-fonts/noto-sans-jp に TTF が入っている。
# 必要なもの: ffmpeg (drawtext が使えるもの)
#
# 中身: 見出し、残り秒数、進み具合のバー (左から伸びる)、毎秒の短いビープ (最後の 3 秒は高い音)。
# 再生できているか、音が出ているか、いつ終わるかが分かるようにしてある。
set -euo pipefail

FONT=${1:?usage: $0 <font.ttf>}
OUT="$(cd "$(dirname "$0")/.." && pwd)/practice/samples/interval-video"
mkdir -p "$OUT"

# make <ファイル名> <秒数> <ラベル> <背景色> <アクセント色> <コーデックの引数...>
make() {
	local name=$1 sec=$2 label=$3 bg=$4 accent=$5
	shift 5
	local work
	work=$(mktemp -d)
	printf '幕間動画サンプル %s' "$label" > "$work/title.txt"
	printf '練習用 / %s 秒' "$sec" > "$work/sub.txt"
	cat > "$work/filter.txt" <<FILTER
[0:v][2:v]overlay=x=-w+w*t/$sec:y=H-h,
drawtext=fontfile='$FONT':textfile='$work/title.txt':fontsize=120:fontcolor=white:x=(w-text_w)/2:y=h/2-200,
drawtext=fontfile='$FONT':textfile='$work/sub.txt':fontsize=56:fontcolor=white@0.8:x=(w-text_w)/2:y=h/2-30,
drawtext=fontfile='$FONT':text='残り %{eif\\:ceil($sec-t)\\:d} 秒':fontsize=160:fontcolor=$accent:x=(w-text_w)/2:y=h/2+90
[v];
[1:a]volume=0.25[a]
FILTER
	ffmpeg -hide_banner -loglevel error -y \
		-f lavfi -i "color=c=$bg:s=1920x1080:r=30:d=$sec" \
		-f lavfi -i "aevalsrc=sin(2*PI*if(gte(t\,$sec-3)\,1320\,880)*t)*lt(mod(t\,1)\,0.12):s=48000:d=$sec" \
		-f lavfi -i "color=c=$accent:s=1920x24:r=30:d=$sec" \
		-filter_complex_script "$work/filter.txt" -map '[v]' -map '[a]' -t "$sec" \
		"$@" "$OUT/$name"
	rm -rf "$work"
	echo "$OUT/$name ($(du -h "$OUT/$name" | cut -f1))"
}

make sample-a-15s.mp4 15 A 0x1d3557 0xffb703 \
	-c:v libx264 -preset slow -crf 26 -pix_fmt yuv420p -c:a aac -b:a 96k -movflags +faststart
make sample-b-30s.webm 30 B 0x2a6f4e 0x8ecae6 \
	-c:v libvpx-vp9 -b:v 0 -crf 40 -row-mt 1 -c:a libopus -b:a 64k
