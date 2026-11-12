#!/usr/bin/env bash
set -euo pipefail

SOURCE_FILE="${1:-}"
if [[ -z "${SOURCE_FILE}" ]]; then
  echo "Usage: $0 /absolute/path/to/video-file" >&2
  exit 2
fi

if [[ ! -f "${SOURCE_FILE}" ]]; then
  echo "Video file does not exist: ${SOURCE_FILE}" >&2
  exit 2
fi

if [[ ! -e /dev/dri/renderD128 ]]; then
  echo "Missing /dev/dri/renderD128; VA-API cannot be tested." >&2
  exit 1
fi

CONTAINER_SOURCE="/test-source/$(basename "${SOURCE_FILE}")"
TEST_COMMAND=(
  /usr/lib/jellyfin-ffmpeg/ffmpeg
  -hide_banner -loglevel error
  -ss 00:00:30 -t 10
  -hwaccel vaapi
  -hwaccel_device /dev/dri/renderD128
  -hwaccel_output_format vaapi
  -i "${CONTAINER_SOURCE}"
  -map 0:v:0
  -vf 'scale_vaapi=w=1280:h=-2:format=nv12'
  -an
  -c:v h264_vaapi
  -f null -
)

echo "Testing Jellyfin VA-API decode, scale, and H.264 encode..."
docker compose run --rm --no-deps \
  --entrypoint /bin/sh \
  -v "${SOURCE_FILE}:${CONTAINER_SOURCE}:ro" \
  jellyfin -c "$(printf '%q ' "${TEST_COMMAND[@]}")"
echo "Hardware transcode test passed."
