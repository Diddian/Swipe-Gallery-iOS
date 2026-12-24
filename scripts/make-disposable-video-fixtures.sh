#!/usr/bin/env bash
# Synthetic video-only source + silent AAC track for A/V preservation tests.
# No user input media, URLs, Photos library or existing file writes.
set -euo pipefail
[[ $# == 1 && "$1" == /* && -d "$1" && -z "$(ls -A "$1")" ]] || exit 64
d="$1"
command -v ffmpeg >/dev/null
command -v ffprobe >/dev/null
ffmpeg -version
make_source() {
  local name="$1" dimensions="$2" codec="$3" fps="$4"
  shift 4
  ffmpeg -hide_banner -loglevel error -nostdin -n -f lavfi -i "color=c=0x34506b:s=$dimensions:r=$fps:d=1" \
    -an -c:v "$codec" -pix_fmt yuv420p -threads 2 "$@" "$d/$name-base.mov"
}
# The full fixture streams remux only 1 second of encoded media repeatedly;
# no 155s re-encoding. Silent AAC is generated continuously to avoid loop drift.
make_source short 320x180 libx264 24 -preset ultrafast
make_source long-h264 3840x2160 libx264 4 -preset ultrafast -bf 0
make_source long-hevc 3840x2160 libx265 4 -preset ultrafast -bf 0 -x265-params pools=none:frame-threads=2:log-level=error:bframes=0 -tag:v hvc1
make_video() {
  local name="$1" base="$2" duration="$3"
  shift 3
  ffmpeg -hide_banner -loglevel error -nostdin -n -stream_loop -1 -display_rotation:v:0 90 -i "$d/$base-base.mov" \
    -f lavfi -i anullsrc=r=48000:cl=stereo -map 0:v:0 -map 1:a:0 -t "$duration" \
    -c:v copy -c:a aac "$@" "$d/$name.mov"
}
make_video short short 4
make_video h264 long-h264 155
make_video hevc long-hevc 155
# MOV muxer adds a tmcd track associated with the existing video.
ffmpeg -hide_banner -loglevel error -nostdin -n -display_rotation:v:0 90 -i "$d/h264.mov" -map 0:v:0 -map 0:a:0 \
  -c copy -timecode 00:00:00:00 "$d/h264-timecode.mov"
for name in short h264 hevc h264-timecode; do
  ffprobe -v error -show_entries stream=codec_name,codec_type,width,height,duration:stream_side_data=rotation \
    -of json "$d/$name.mov" > "$d/$name-probe.json"
done
python3 - "$d" <<'PY'
import json,sys
from pathlib import Path
p=Path(sys.argv[1])
for name in ("short","h264","hevc","h264-timecode"):
    tracks=json.loads((p/(name+"-probe.json")).read_text())["streams"]
    video=[t for t in tracks if t["codec_type"]=="video"]
    audio=[t for t in tracks if t["codec_type"]=="audio"]
    data=[t for t in tracks if t["codec_type"]=="data"]
    expected=(320,180,4) if name=="short" else (3840,2160,155)
    assert len(video)==len(audio)==1
    v=video[0]
    assert (v["width"],v["height"])==expected[:2] and abs(float(v["duration"])-expected[2])<0.05
    assert v["codec_name"]==("hevc" if name=="hevc" else "h264")
    assert audio[0]["codec_name"]=="aac" and abs(float(audio[0]["duration"])-expected[2])<0.05
    assert any(abs(t.get("rotation",0))==90 for t in v.get("side_data_list",[]))
    assert len(data)==int(name=="h264-timecode")
    print("verified synthetic fixture:",name,expected)
PY
