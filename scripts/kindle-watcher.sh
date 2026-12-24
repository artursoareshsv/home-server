#!/usr/bin/env bash
set -Eeuo pipefail

: "${KINDLE_EMAIL:?KINDLE_EMAIL is required}"
: "${KINDLE_SMTP_FROM:?KINDLE_SMTP_FROM is required}"
: "${KINDLE_SMTP_USERNAME:?KINDLE_SMTP_USERNAME is required}"
: "${KINDLE_SMTP_PASSWORD:?KINDLE_SMTP_PASSWORD is required}"

WATCH_DIR="${KINDLE_WATCH_DIR:-/library}"
STATE_DIR="${KINDLE_STATE_DIR:-/state}"
INTERVAL="${KINDLE_POLL_INTERVAL:-300}"
SMTP_HOST="${KINDLE_SMTP_HOST:-smtp.gmail.com}"
SMTP_PORT="${KINDLE_SMTP_PORT:-587}"
SMTP_PASSWORD="${KINDLE_SMTP_PASSWORD// /}"
KCC_PROFILE="${KINDLE_PROFILE:-KPW5}"

mkdir -p "${STATE_DIR}/sent" "${STATE_DIR}/converted"

log() {
  printf "[kindle] %s\n" "$*"
}

file_key() {
  printf "%s" "$1" | sha256sum | cut -d" " -f1
}

mark_existing_without_sending() {
  find "${WATCH_DIR}" -type f -iname "*.cbz" -print0 |
    while IFS= read -r -d "" book; do
      key=$(file_key "${book#"${WATCH_DIR}"/}")
      : > "${STATE_DIR}/sent/${key}.sent"
    done
  : > "${STATE_DIR}/initialized"
  log "Existing CBZ files marked as already present; only future files will be sent automatically."
}

fit_epub_page_dimensions() {
  local epub="$1"
  python3 - "${epub}" <<'PY'
import os
import re
import sys
import zipfile

path = sys.argv[1]
tmp = f"{path}.tmp"
with zipfile.ZipFile(path, "r") as zin:
    opf_name = next(n for n in zin.namelist() if n.endswith(".opf"))
    opf = zin.read(opf_name).decode("utf-8")
    res = re.search(
        r'<meta name="original-resolution" content="(\d+)x(\d+)"/>',
        opf,
    )
    if not res:
        raise SystemExit("original-resolution metadata not found")
    dev_w, dev_h = map(int, res.groups())

    with zipfile.ZipFile(tmp, "w") as zout:
        for item in zin.infolist():
            data = zin.read(item.filename)
            if item.filename.endswith(".xhtml"):
                text = data.decode("utf-8")
                if '<meta name="viewport"' not in text:
                    zout.writestr(item, data)
                    continue
                # KCC's HQ mode keeps the source-resolution image for zoom and
                # panel view, but its main <img> must be displayed at the
                # device-fitted viewport size or Kindle renders it oversized.
                main = re.search(
                    r'(<div style="display:none;">\.</div>\s*<img )'
                    r'width="(\d+)" height="(\d+)"',
                    text,
                )
                if not main:
                    raise SystemExit(
                        f"main image not found in {item.filename}"
                    )
                img_w, img_h = int(main.group(2)), int(main.group(3))
                if img_w * dev_h > img_h * dev_w:
                    disp_w, disp_h = dev_w, max(1, int(img_h * dev_w / img_w))
                else:
                    disp_w, disp_h = max(1, int(img_w * dev_h / img_h)), dev_h
                viewport = re.search(
                    r'<meta name="viewport" content="width=\d+, height=\d+"/>',
                    text,
                )
                if not viewport:
                    raise SystemExit(
                        f"viewport not found in {item.filename}"
                    )
                text = re.sub(
                    r'<meta name="viewport" content="width=\d+, height=\d+"/>',
                    f'<meta name="viewport" content="width={disp_w}, height={disp_h}"/>',
                    text,
                    count=1,
                )
                text = re.sub(
                    r'(<div style="display:none;">\.</div>\s*<img )'
                    r'width="\d+" height="\d+"',
                    rf'\1width="{disp_w}" height="{disp_h}"',
                    text,
                    count=1,
                )
                data = text.encode("utf-8")
            zout.writestr(item, data)
os.replace(tmp, path)
PY
}

send_book() {
  local book="$1"
  local relative="${book#"${WATCH_DIR}"/}"
  local key output subject attachment_name tmp_dir generated kcc_log
  key=$(file_key "${relative}")
  output="${STATE_DIR}/converted/${key}.epub"
  subject="$(basename "${book%.*}")"
  attachment_name="$(printf '%s' "${subject}" | tr -d '\r\n/')"
  [[ -n "${attachment_name}" ]] || attachment_name="${key}"

  if [[ -f "${STATE_DIR}/sent/${key}.sent" ]]; then
    return 0
  fi

  tmp_dir="$(mktemp -d "${STATE_DIR}/converted/.${key}.XXXXXX")"
  kcc_log="${tmp_dir}/kcc.log"

  log "Converting ${relative} with KCC (${KCC_PROFILE})"
  # Keep source pixels for zoom/panel view: the Dockerfile raises KCC's HQ
  # target so images are not resampled, and fit_epub_page_dimensions() scales
  # only the displayed page to the device viewport. JPEG quality 90 limits
  # recompression loss while staying within the Gmail attachment limit.
  if ! kcc-c2e \
      --profile "${KCC_PROFILE}" \
      --format EPUB \
      --manga-style \
      --hq \
      --jpeg-quality 90 \
      --output "${tmp_dir}" \
      --filename "${attachment_name}" \
      "${book}" >"${kcc_log}" 2>&1; then
    log "KCC conversion failed for ${relative}:"
    tail -n 20 "${kcc_log}" >&2 || true
    rm -rf "${tmp_dir}"
    return 1
  fi

  generated="${tmp_dir}/${attachment_name}.epub"
  if [[ ! -s "${generated}" ]]; then
    log "KCC did not produce an EPUB for ${relative}"
    tail -n 20 "${kcc_log}" >&2 || true
    rm -rf "${tmp_dir}"
    return 1
  fi

  if ! fit_epub_page_dimensions "${generated}"; then
    log "Failed to normalize page dimensions for ${relative}"
    rm -rf "${tmp_dir}"
    return 1
  fi

  mv -f "${generated}" "${output}"
  ln "${output}" "${tmp_dir}/${attachment_name}.epub"

  log "Sending ${relative} to Kindle"
  if ! calibre-smtp \
    --attachment "${tmp_dir}/${attachment_name}.epub" \
    --subject "${subject}" \
    --relay "${SMTP_HOST}" \
    --port "${SMTP_PORT}" \
    --encryption-method TLS \
    --username "${KINDLE_SMTP_USERNAME}" \
    --password "${SMTP_PASSWORD}" \
    "${KINDLE_SMTP_FROM}" "${KINDLE_EMAIL}" \
    "Sent by the home manga server." >/dev/null; then
    log "Failed to send ${relative} to Kindle; it will be retried."
    rm -rf "${tmp_dir}"
    return 1
  fi
  rm -rf "${tmp_dir}"

  : > "${STATE_DIR}/sent/${key}.sent"
  log "Delivered ${relative}"
}

if [[ ! -f "${STATE_DIR}/initialized" ]]; then
  mark_existing_without_sending
fi

while true; do
  find "${WATCH_DIR}" -type f -iname "*.cbz" -print0 |
    while IFS= read -r -d "" book; do
      send_book "${book}" || log "Delivery failed for ${book}; it will be retried."
    done
  sleep "${INTERVAL}"
done
