#!/usr/bin/env bash
# Sets up this server (Amazon EC2, Ubuntu/Debian/Amazon Linux) as the clinic app's update server.
#
# Run once over SSH:
#   curl -fsSL https://github.com/rayan23923-cell/tab-host/releases/latest/download/install-mirror.sh | sudo bash
#
# What it does:
#   - installs nginx and serves /var/www/azo-updates at http://<this server>/azo-updates/
#   - every 10 minutes copies the newest release from GitHub (latest.json + the APK), checking
#     the APK's SHA-256 before publishing it, and keeps the previous APK for safety
# The app asks this server first and falls back to GitHub, so nothing breaks if it is down.
# Port 80 must be open in the instance's security group.
set -euo pipefail

# The clinic's AWS server already mirrors releases with Caddy (which owns ports 80/443 and serves
# other sites): https://dental.azoclinic.duckdns.org/downloads/azo-updates/latest.json.
# Don't run this there. It is only for a fresh server with nothing on port 80.
if command -v caddy >/dev/null 2>&1 || pgrep -x caddy >/dev/null 2>&1; then
  echo "Caddy is running here; this script would fight it for port 80. Not changing anything." >&2
  exit 1
fi

REPO="rayan23923-cell/tab-host"
WEB_ROOT="/var/www/azo-updates"
SYNC="/usr/local/bin/azo-updates-sync"

if [ "$(id -u)" -ne 0 ]; then echo "Run with sudo" >&2; exit 1; fi

if ! command -v nginx >/dev/null 2>&1; then
  if command -v apt-get >/dev/null 2>&1; then
    apt-get update -y && apt-get install -y nginx curl
  elif command -v dnf >/dev/null 2>&1; then
    dnf install -y nginx curl
  elif command -v yum >/dev/null 2>&1; then
    yum install -y nginx curl
  else
    echo "Install nginx yourself, then run this again" >&2; exit 1
  fi
fi

mkdir -p "$WEB_ROOT"

LOCATION='location /azo-updates/ {
        alias /var/www/azo-updates/;
        types { application/vnd.android.package-archive apk; application/json json; }
        add_header Cache-Control "no-cache" always;
    }'
# Other sites already on this nginx? Then only add the location to them by hand (printed below).
others=$(ls /etc/nginx/sites-enabled 2>/dev/null | grep -v '^default$' || true)
others="$others$(ls /etc/nginx/conf.d 2>/dev/null | grep -v '^azo-updates.conf$' | grep '\.conf$' || true)"
if [ -n "$others" ]; then
  echo "nginx already serves other sites ($others)."
  echo "Add this inside the server block that answers on port 80, then run: sudo nginx -s reload"
  echo "    $LOCATION"
else
  # A fresh nginx: replace the welcome page with the update folder.
  rm -f /etc/nginx/sites-enabled/default
  sed -i 's/^\(\s*listen\s.*\)default_server/\1/' /etc/nginx/nginx.conf || true
  cat > /etc/nginx/conf.d/azo-updates.conf <<NGINX
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    $LOCATION
}
NGINX
fi

cat > "$SYNC" <<SYNCSCRIPT
#!/usr/bin/env bash
# Copies the newest clinic app release from GitHub into $WEB_ROOT.
set -euo pipefail
BASE="https://github.com/$REPO/releases/latest/download"
ROOT="$WEB_ROOT"
TMP="\$(mktemp -d)"
trap 'rm -rf "\$TMP"' EXIT
# latest.json is the edition with the server, latest-clinic.json the clinic-only edition.
for feed in latest.json latest-clinic.json; do
  curl -fsSL --retry 3 "\$BASE/\$feed" -o "\$TMP/\$feed" || continue
  new=\$(grep -o '"versionCode": *[0-9]*' "\$TMP/\$feed" | grep -o '[0-9]*\$')
  old=0
  if [ -f "\$ROOT/\$feed" ]; then old=\$(grep -o '"versionCode": *[0-9]*' "\$ROOT/\$feed" | grep -o '[0-9]*\$' || echo 0); fi
  [ "\$new" -gt "\$old" ] || continue
  file=\$(grep -o '"file": *"[^"]*"' "\$TMP/\$feed" | sed 's/.*"\\([^"]*\\)"\$/\\1/')
  sha=\$(grep -o '"sha256": *"[^"]*"' "\$TMP/\$feed" | sed 's/.*"\\([^"]*\\)"\$/\\1/')
  curl -fsSL --retry 3 "\$BASE/\$file" -o "\$TMP/\$file"
  echo "\$sha  \$TMP/\$file" | sha256sum -c - >/dev/null
  install -m 644 "\$TMP/\$file" "\$ROOT/\$file"
  install -m 644 "\$TMP/\$feed" "\$ROOT/\$feed.new" && mv "\$ROOT/\$feed.new" "\$ROOT/\$feed"
  echo "Published \$file (versionCode \$new)"
done
# Keep the newest two versions of each edition.
ls -1t "\$ROOT"/azo-clinic-only-*.apk 2>/dev/null | tail -n +3 | xargs -r rm -f
ls -1t "\$ROOT"/azo-clinic-[0-9]*.apk 2>/dev/null | tail -n +3 | xargs -r rm -f
SYNCSCRIPT
chmod 755 "$SYNC"

cat > /etc/cron.d/azo-updates <<CRON
*/10 * * * * root $SYNC >> /var/log/azo-updates.log 2>&1
CRON
chmod 644 /etc/cron.d/azo-updates

nginx -t
systemctl enable --now nginx >/dev/null 2>&1 || true
systemctl reload nginx || service nginx reload || true
command -v crond >/dev/null 2>&1 && systemctl enable --now crond >/dev/null 2>&1 || true

"$SYNC" || echo "First sync failed; it will retry every 10 minutes."

IP=$(curl -fsS --max-time 3 http://checkip.amazonaws.com 2>/dev/null || hostname -I | awk '{print $1}')
echo
echo "Done. The app's update address is: http://$IP/azo-updates/latest.json"
echo "Check it in a browser. If it does not open, allow port 80 (HTTP) in the instance's security group."
