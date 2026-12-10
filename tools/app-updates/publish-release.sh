#!/usr/bin/env bash
# Publishes a signed clinic-app APK as a GitHub Release that the app's updater (and the clinic's
# update server, see install-mirror.sh) picks up.
#
#   tools/app-updates/publish-release.sh <apk> "<Arabic notes>" "<English notes>" [--mandatory] [--mirror URL]
#
# Needs: gh (authenticated for rayan23923-cell/tab-host), apksigner or keytool, sha256sum, python3.
# The APK must be signed with the clinic key (SHA-256 1c62df62…): an APK with any other key can't
# install over the existing app, and uninstalling would delete the clinic database.
set -euo pipefail

REPO="rayan23923-cell/tab-host"
EXPECTED_CERT_PREFIX="1c62df62"
APK="$1"; NOTES_AR="${2:-}"; NOTES_EN="${3:-}"; shift 3 || true
MANDATORY=false; MIRROR=""
while [ $# -gt 0 ]; do
  case "$1" in
    --mandatory) MANDATORY=true ;;
    --mirror) MIRROR="$2"; shift ;;
  esac
  shift
done
HERE="$(cd "$(dirname "$0")" && pwd)"
PUBSPEC="$HERE/../../clinic-app/pubspec.yaml"
VERSION_LINE=$(grep '^version:' "$PUBSPEC" | awk '{print $2}')
NAME="${VERSION_LINE%%+*}"; CODE="${VERSION_LINE##*+}"

# 1. Signing key check
CERT=$( (apksigner verify --print-certs "$APK" 2>/dev/null || keytool -printcert -jarfile "$APK") | grep -i 'SHA-256' | head -1 | sed 's/.*: *//' | tr -d ': ' | tr 'A-F' 'a-f')
case "$CERT" in
  "$EXPECTED_CERT_PREFIX"*) ;;
  *) echo "Refusing: APK is signed with $CERT, not the clinic key" >&2; exit 1 ;;
esac

FILE="azo-clinic-$NAME.apk"
OUT="$(mktemp -d)"
cp "$APK" "$OUT/$FILE"
SHA=$(sha256sum "$OUT/$FILE" | cut -d' ' -f1)
SIZE=$(stat -c %s "$OUT/$FILE")
python3 - "$OUT/latest.json" <<PY
import json, sys, datetime
data = {
  "versionCode": int("$CODE"), "versionName": "$NAME", "file": "$FILE",
  "sha256": "$SHA", "sizeBytes": $SIZE, "mandatory": $( $MANDATORY && echo True || echo False ),
  "notesAr": """$NOTES_AR""", "notesEn": """$NOTES_EN""",
  "releaseDate": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
}
if "$MIRROR": data["mirror"] = "$MIRROR"
json.dump(data, open(sys.argv[1], "w"), ensure_ascii=False, indent=2)
PY
cp "$HERE/install-mirror.sh" "$OUT/install-mirror.sh"

# 2. Release + assets (latest.json last, so nobody sees the release before its APK is there)
TAG="app-v$NAME"
BODY=$(printf '%s\n\n%s\n\nversionCode %s · sha256 %s' "$NOTES_AR" "$NOTES_EN" "$CODE" "$SHA")
ID=$(gh api -X POST "repos/$REPO/releases" -f tag_name="$TAG" -f name="Azo Clinic $NAME" -f body="$BODY" -F make_latest=true --jq .id)
upload() {
  gh api -X POST "https://uploads.github.com/repos/$REPO/releases/$ID/assets?name=$(basename "$1")" \
    -H "Content-Type: $2" --input "$1" --jq .browser_download_url
}
upload "$OUT/$FILE" application/vnd.android.package-archive
upload "$OUT/install-mirror.sh" text/x-shellscript
upload "$OUT/latest.json" application/json
echo "Published $TAG (versionCode $CODE)"
