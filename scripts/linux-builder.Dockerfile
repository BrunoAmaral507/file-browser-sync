# Builds the Linux desktop packages (.deb + AppImage) on a machine that is not
# Linux (this project is developed on Windows). Ubuntu 22.04 on purpose: the
# binaries link against its glibc, so they also run on older distributions.
#
#   docker build -t fbsync-linux-builder -f scripts/linux-builder.Dockerfile scripts
#   docker run --rm -v "$PWD:/repo:ro" -v "$PWD/dist:/out" fbsync-linux-builder
#
# The checkout is mounted read-only and copied inside: building in place would
# leave Linux paths in apps/.dart_tool and break the host's own Flutter.
FROM ubuntu:22.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl git unzip xz-utils file zip \
      clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev libsecret-1-dev \
      libstdc++-12-dev dpkg-dev rsync \
      xvfb xauth dbus-x11 gnome-keyring libsecret-tools x11-apps imagemagick \
    && rm -rf /var/lib/apt/lists/*
# Same Flutter as the Windows build, so the Linux and Windows 1.0.0 are the same app.
ARG FLUTTER_VERSION=3.47.8
RUN git clone --depth 1 -b "$FLUTTER_VERSION" https://github.com/flutter/flutter.git /opt/flutter \
    && /opt/flutter/bin/flutter config --no-analytics --enable-linux-desktop >/dev/null \
    && /opt/flutter/bin/flutter precache --linux >/dev/null
ENV PATH=/opt/flutter/bin:$PATH
# appimagetool cannot mount itself without FUSE inside a container.
ENV APPIMAGE_EXTRACT_AND_RUN=1
# Old packages in the host's dist/ are not copied in, so only this run's land in /out.
CMD rsync -a --exclude '/apps/**/build/' --exclude .dart_tool \
      --exclude /dist/deb --exclude /dist/appimage --exclude '/dist/*.exe' \
      --exclude '/dist/*.apk' --exclude '/dist/*.deb' --exclude '/dist/*.AppImage' \
      --exclude /server/frontend/node_modules /repo/ /src/ \
    && cd /src && git config --global --add safe.directory /src \
    && bash scripts/package-linux.sh && bash scripts/package-linux-appimage.sh \
    && cp dist/*.deb dist/*.AppImage /out/
