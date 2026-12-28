#!/usr/bin/env bash
# Navix one-line installer for Proxmox. Run on the Proxmox HOST shell:
#   bash -c "$(curl -fsSL https://raw.githubusercontent.com/nh-rhu/navix-host-studio/main/proxmox/install.sh)"
# Options (env vars): REPO, BRANCH, GITHUB_TOKEN (private repo), plus CTID CT_STORAGE BRIDGE DISK_GB.
set -euo pipefail
REPO="${REPO:-nh-rhu/navix-host-studio}"
BRANCH="${BRANCH:-main}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

if [ -n "${GITHUB_TOKEN:-}" ]; then
  URL="https://api.github.com/repos/$REPO/tarball/$BRANCH"
  AUTH=(-H "Authorization: Bearer $GITHUB_TOKEN")
else
  URL="https://codeload.github.com/$REPO/tar.gz/refs/heads/$BRANCH"
  AUTH=()
fi

echo "==> Downloading Navix from $REPO"
curl -fsSL -L "${AUTH[@]}" "$URL" -o /root/navix.tar.gz \
  || { echo "ERROR: download failed. Is the repo public (or GITHUB_TOKEN set)?" >&2; exit 1; }
mkdir -p "$WORK/src"
tar xzf /root/navix.tar.gz -C "$WORK/src" --strip-components=1
[ -f "$WORK/src/proxmox/install-lxc.sh" ] || { echo "ERROR: expected backend/ frontend/ proxmox/ in the repo." >&2; exit 1; }
bash "$WORK/src/proxmox/install-lxc.sh" /root/navix.tar.gz
