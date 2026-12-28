#!/usr/bin/env bash
# Run on the Proxmox HOST shell. Creates a Debian 12 LXC, builds Navix inside it and starts it.
# Usage: bash install-lxc.sh /root/navix.tar.gz
# Optional env vars: CTID CT_NAME CT_STORAGE TPL_STORAGE BRIDGE BUILD_MEM RUN_MEM DISK_GB
set -euo pipefail
die() { echo "ERROR: $*" >&2; exit 1; }
command -v pct >/dev/null || die "pct not found. Run this on the Proxmox host."
[ "$(id -u)" -eq 0 ] || die "Run as root."

SRC="${1:-/root/navix.tar.gz}"
[ -f "$SRC" ] || die "Tarball not found: $SRC (pass its path as the first argument)"
CTID="${CTID:-$(pvesh get /cluster/nextid)}"
CT_NAME="${CT_NAME:-navix}"
CT_STORAGE="${CT_STORAGE:-local-lvm}"
TPL_STORAGE="${TPL_STORAGE:-local}"
BRIDGE="${BRIDGE:-vmbr0}"
BUILD_MEM="${BUILD_MEM:-2048}"   # MB, needed only while compiling
RUN_MEM="${RUN_MEM:-512}"        # MB, used once installed
DISK_GB="${DISK_GB:-8}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Optional AI API key: set AI_API_KEY=... beforehand, or type it when asked (hidden). Enter skips it.
if [ -z "${AI_API_KEY:-}" ] && [ -t 0 ]; then
  read -rsp "Paste your AI API key (Enter to skip, add later with navix-set-key): " AI_API_KEY || true
  echo
fi

echo "==> Container $CTID ($CT_NAME) on $CT_STORAGE, bridge $BRIDGE"
pveam update >/dev/null 2>&1 || true
TPL="$(pveam list "$TPL_STORAGE" | awk '/debian-12-standard/ {print $1}' | sort -V | tail -1 || true)"
if [ -z "$TPL" ]; then
  NAME="$(pveam available --section system | awk '/debian-12-standard/ {print $2}' | sort -V | tail -1)"
  [ -n "$NAME" ] || die "Could not find a Debian 12 template."
  echo "==> Downloading template $NAME"
  pveam download "$TPL_STORAGE" "$NAME"
  TPL="$TPL_STORAGE:vztmpl/$NAME"
fi

pct create "$CTID" "$TPL" \
  --hostname "$CT_NAME" --cores 2 --memory "$BUILD_MEM" --swap 1024 \
  --rootfs "$CT_STORAGE:$DISK_GB" --net0 "name=eth0,bridge=$BRIDGE,ip=dhcp" \
  --unprivileged 1 --features nesting=1 --onboot 1 --start 1

echo "==> Waiting for network"
for _ in $(seq 1 40); do
  pct exec "$CTID" -- getent hosts deb.debian.org >/dev/null 2>&1 && break
  sleep 2
done
pct exec "$CTID" -- getent hosts deb.debian.org >/dev/null 2>&1 || die "Container has no network/DNS. Check the bridge ($BRIDGE) and DHCP, then run: pct destroy $CTID"

pct push "$CTID" "$SRC" /tmp/navix.tar.gz
pct push "$CTID" "$HERE/setup-inside.sh" /tmp/setup-inside.sh
if [ -n "${AI_API_KEY:-}" ]; then
  KEYFILE="$(mktemp)"; chmod 600 "$KEYFILE"; printf '%s' "$AI_API_KEY" > "$KEYFILE"
  pct push "$CTID" "$KEYFILE" /tmp/navix.aikey --perms 600
  rm -f "$KEYFILE"
fi
echo "==> Building inside the container (first build takes several minutes)"
pct exec "$CTID" -- bash /tmp/setup-inside.sh /tmp/navix.tar.gz

pct set "$CTID" --memory "$RUN_MEM" --swap 256
IP="$(pct exec "$CTID" -- hostname -I | awk '{print $1}')"
echo
echo "Navix is running."
echo "  Open:    http://$IP:8080"
echo "  Config:  pct exec $CTID -- nano /opt/navix/.env   (then: pct exec $CTID -- systemctl restart navix)"
echo "  AI key:  pct exec $CTID -- navix-set-key      (set or change it any time)"
echo "  Logs:    pct exec $CTID -- journalctl -u navix -f"
echo "  Update:  pct push $CTID new.tar.gz /tmp/new.tar.gz && pct exec $CTID -- navix-update /tmp/new.tar.gz"
echo "  Backup:  use Proxmox backups (vzdump) of container $CTID; data lives in /var/lib/navix"
