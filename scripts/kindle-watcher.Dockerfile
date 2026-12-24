FROM lscr.io/linuxserver/calibre:latest

# Pin KCC to the first post-v13.0.4 commit with the CLI/PySide6 dependency
# removed; move to the next release tag once it is published.
ARG KCC_COMMIT=25413b69143655c41784682909fc85163f6a54e5

# KCC pins HQ magnification at 1.5x. Raise the internal target high enough that
# source page pixels are never resampled; the watcher fits each page's display
# viewport to the device separately.
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends 7zip unrar-free libarchive-tools; \
    rm -rf /var/lib/apt/lists/*; \
    mkdir -p /opt/kcc; \
    curl -fsSL "https://github.com/ciromattia/kcc/archive/${KCC_COMMIT}.tar.gz" \
      | tar -xz --strip-components=1 -C /opt/kcc; \
    python3 -m venv /opt/kcc-venv; \
    /opt/kcc-venv/bin/pip install --no-cache-dir --upgrade pip; \
    /opt/kcc-venv/bin/pip install --no-cache-dir -r /opt/kcc/requirements-docker.txt; \
    sed -i \
      -e 's/self\.size\[0\] \* 1\.5/self.size[0] * 10.0/' \
      -e 's/self\.size\[1\] \* 1\.5/self.size[1] * 10.0/' \
      /opt/kcc/kindlecomicconverter/image.py; \
    sed -i \
      -e 's/imgsizeframe\[0\] \/\/ 1\.5/imgsizeframe[0] \/\/ 10.0/' \
      -e 's/imgsizeframe\[1\] \/\/ 1\.5/imgsizeframe[1] \/\/ 10.0/' \
      /opt/kcc/kindlecomicconverter/comic2ebook.py; \
    grep -q 'self.size\[0\] \* 10.0' /opt/kcc/kindlecomicconverter/image.py; \
    grep -q 'imgsizeframe\[1\] \/\/ 10.0' /opt/kcc/kindlecomicconverter/comic2ebook.py; \
    if ! command -v 7z >/dev/null; then ln -s /usr/bin/7zz /usr/local/bin/7z; fi; \
    printf '%s\n' '#!/bin/sh' 'exec /opt/kcc-venv/bin/python /opt/kcc/kcc-c2e.py "$@"' \
      > /usr/local/bin/kcc-c2e; \
    chmod 0755 /usr/local/bin/kcc-c2e; \
    kcc-c2e --help >/dev/null
