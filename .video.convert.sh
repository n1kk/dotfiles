to-mp4() {
  local in="$1"
  [ -z "$in" ] && { echo "usage: to_mp4 <file>"; return 1; }
  [ -f "$in" ] || { echo "no such file: $in"; return 1; }
  local out="${in%.*}.mp4"
  [ "$in" = "$out" ] && out="${in%.*}_qt.mp4"

  local codec pixfmt
  codec=$(ffprobe -v error -select_streams v:0 -show_entries stream=codec_name -of default=nw=1:nk=1 "$in")
  pixfmt=$(ffprobe -v error -select_streams v:0 -show_entries stream=pix_fmt -of default=nw=1:nk=1 "$in")

  if [ "$codec" = "h264" ] && [ "$pixfmt" = "yuv420p" ]; then
    # already QuickTime-friendly: just remux + move moov atom to front
    ffmpeg -i "$in" -c copy -movflags +faststart "$out"
  else
    # re-encode to editable H.264: yuv420p, high profile, faststart
    ffmpeg -i "$in" \
      -c:v libx264 -profile:v high -pix_fmt yuv420p -crf 18 -preset slow \
      -c:a aac -b:a 192k -movflags +faststart "$out"
  fi
}
