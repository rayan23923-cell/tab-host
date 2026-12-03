#!/usr/bin/env bash
# Builds the browser version of clinic-app and bundles it into the clinic-system server, so the
# server serves it at its own address (http://<server-ip>:8080/). Run this before building the
# server (clinic-system :api / desktop-host) or the APK that carries it (clinic-host).
#
# The output lands in clinic-system/api/src/main/resources/webui/ (git-ignored: it is a build
# product, ~25 MB). Without it the server simply runs API-only, exactly as before.
set -euo pipefail

APP_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$APP_DIR/../clinic-system/api/src/main/resources/webui"

cd "$APP_DIR"
flutter pub get
# --no-web-resources-cdn: the page must load fully from the clinic server, with no internet.
flutter build web --release --no-web-resources-cdn

rm -rf "$DEST"
mkdir -p "$DEST"
cp -R build/web/. "$DEST/"
# Debug symbols and the renderers a default (JavaScript) build never loads: about half the size.
find "$DEST" -name '*.symbols' -delete
rm -f "$DEST"/canvaskit/skwasm* "$DEST"/canvaskit/wimp*

echo "Web UI bundled into $DEST ($(du -sh "$DEST" | cut -f1))"
