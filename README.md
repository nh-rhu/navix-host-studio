# Navix
- `backend/`  Rust (Axum) API + publishing. See backend/README.md.
- `frontend/` Drag-and-drop editor (served by the backend).
- `proxmox/`  One-command installer for Proxmox (LXC).

## Proxmox quick install
1. Copy `navix.tar.gz` to the Proxmox host (e.g. to /root) with scp or the web UI.
2. In the Proxmox shell:
   ```
   cd /root && tar xzf navix.tar.gz
   bash navix/proxmox/install-lxc.sh /root/navix.tar.gz
   ```
3. Open the URL it prints (http://<container-ip>:8080) and register your account.

Options (env vars before the command): `CTID=120 CT_STORAGE=local-zfs BRIDGE=vmbr1 DISK_GB=10`.
Update later: `pct push <id> new.tar.gz /tmp/new.tar.gz && pct exec <id> -- navix-update /tmp/new.tar.gz`
(settings in /opt/navix/.env and data in /var/lib/navix are kept).
Put your reverse proxy / Cloudflare tunnel in front of port 8080 for HTTPS and your domains.
