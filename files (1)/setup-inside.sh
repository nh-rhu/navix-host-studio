#!/usr/bin/env bash
# Runs INSIDE the container (Debian/Ubuntu). Installs, or updates, Navix.
# Usage: setup-inside.sh /path/to/navix.tar.gz
set -euo pipefail
TARBALL="${1:?usage: $0 /path/to/navix.tar.gz}"
APP=/opt/navix
SRC=/opt/navix-src
DATA=/var/lib/navix
export DEBIAN_FRONTEND=noninteractive

echo "==> Installing build tools"
apt-get update -qq
apt-get install -y -qq build-essential pkg-config curl ca-certificates openssl tar >/dev/null

if [ ! -x /root/.cargo/bin/cargo ]; then
  echo "==> Installing Rust"
  curl -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal >/dev/null
fi
export PATH="/root/.cargo/bin:$PATH"

id navix >/dev/null 2>&1 || useradd -r -m -d "$DATA" -s /usr/sbin/nologin navix
mkdir -p "$APP" "$SRC" "$DATA/published" "$DATA/uploads"

echo "==> Unpacking source"
rm -rf "${SRC:?}"/*
tar xzf "$TARBALL" -C "$SRC" --strip-components=1

echo "==> Compiling (release)"
( cd "$SRC/backend" && cargo build --release )

install -m 755 "$SRC/backend/target/release/navix" "$APP/navix"
rm -rf "$APP/frontend" && cp -r "$SRC/frontend" "$APP/frontend"

if [ ! -f "$APP/.env" ]; then
  echo "==> Writing $APP/.env"
  cat > "$APP/.env" <<ENV
DATABASE_URL=sqlite://$DATA/navix.db
BIND_ADDR=0.0.0.0:8080
JWT_SECRET=$(openssl rand -hex 32)
JWT_TTL_HOURS=24
PUBLISH_DIR=$DATA/published
UPLOAD_DIR=$DATA/uploads
FRONTEND_DIR=$APP/frontend
AI_API_KEY=
AI_API_URL=https://api.anthropic.com/v1/messages
AI_MODEL=claude-sonnet-5-5
RUST_LOG=info,tower_http=info
ENV
fi
if [ -f /tmp/navix.aikey ]; then
  KEY="$(tr -d '[:space:]' < /tmp/navix.aikey)"; KEY="${KEY//\"/}"; KEY="${KEY//\'/}"
  rm -f /tmp/navix.aikey
  if [ -n "$KEY" ]; then
    grep -v '^AI_API_KEY=' "$APP/.env" > "$APP/.env.new" || true
    printf 'AI_API_KEY=%s\n' "$KEY" >> "$APP/.env.new"
    mv "$APP/.env.new" "$APP/.env"
  fi
fi

cat > /usr/local/bin/navix-set-key <<'HELPER'
#!/usr/bin/env bash
# Set or change the AI API key, then restart Navix. Run inside the container as root.
set -euo pipefail
ENVF=/opt/navix/.env
[ "$(id -u)" -eq 0 ] || { echo "Run as root" >&2; exit 1; }
KEY="${1:-}"
if [ -z "$KEY" ]; then read -rsp "Paste your AI API key: " KEY; echo; fi
KEY="$(printf '%s' "$KEY" | tr -d '[:space:]')"; KEY="${KEY//\"/}"; KEY="${KEY//\'/}"
[ -n "$KEY" ] || { echo "No key entered." >&2; exit 1; }
grep -v '^AI_API_KEY=' "$ENVF" > "$ENVF.new" || true
printf 'AI_API_KEY=%s\n' "$KEY" >> "$ENVF.new"
chown root:navix "$ENVF.new"; chmod 640 "$ENVF.new"; mv "$ENVF.new" "$ENVF"
systemctl restart navix
echo "AI key saved and Navix restarted."
HELPER
chmod +x /usr/local/bin/navix-set-key
chown -R navix: "$DATA"
chown root:navix "$APP/.env"; chmod 640 "$APP/.env"

cat > /etc/systemd/system/navix.service <<UNIT
[Unit]
Description=Navix
After=network-online.target
Wants=network-online.target

[Service]
User=navix
Group=navix
WorkingDirectory=$APP
EnvironmentFile=$APP/.env
ExecStart=$APP/navix
Restart=on-failure
RestartSec=3
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=$DATA

[Install]
WantedBy=multi-user.target
UNIT

# keep this script as the updater
cp "$0" /usr/local/bin/navix-update && chmod +x /usr/local/bin/navix-update

systemctl daemon-reload
systemctl enable navix >/dev/null 2>&1
systemctl restart navix

rm -rf "$SRC/backend/target"   # free ~1 GB; the next update rebuilds

echo "==> Waiting for the server"
for _ in $(seq 1 20); do
  curl -fsS http://127.0.0.1:8080/api/health >/dev/null 2>&1 && { echo "Healthy."; exit 0; }
  sleep 1
done
echo "Server did not answer. Check: journalctl -u navix -n 50" >&2
exit 1
