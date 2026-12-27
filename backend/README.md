# Navix (Rust backend + visual editor)

Axum + Tokio + SQLx (SQLite) + Serde + Tower + Tracing. Argon2id passwords, JWT bearer auth.
Layout: `backend/` (this folder) and `../frontend/` (static editor, served by the backend at `/`).
Status: compiles, 14 tests pass; the editor was smoke-tested against the real server.

## Setup (Windows)
1. Install Rust from https://rustup.rs and the "Visual Studio Build Tools" (C++ workload).
2. In PowerShell:
   ```
   cd backend
   copy .env.example .env      # then edit JWT_SECRET (32+ random chars)
   cargo run
   ```
   No OpenSSL needed (TLS is rustls). Server: http://127.0.0.1:8080
3. Tests: `cargo test`

## Setup (Ubuntu Server)
```
sudo apt install -y build-essential pkg-config curl
curl https://sh.rustup.rs -sSf | sh
cd backend && cp .env.example .env && nano .env
cargo build --release          # tip: build on your PC if the server has < 1.5 GB RAM
sudo useradd -r -s /usr/sbin/nologin navix
sudo mkdir -p /opt/navix && sudo cp target/release/navix /opt/navix/
sudo cp .env /opt/navix/.env && sudo chown -R navix: /opt/navix
```
`/etc/systemd/system/navix.service`:
```
[Unit]
Description=Navix
After=network.target
[Service]
User=navix
WorkingDirectory=/opt/navix
ExecStart=/opt/navix/navix
Restart=on-failure
[Install]
WantedBy=multi-user.target
```
`sudo systemctl enable --now navix`. Keep `BIND_ADDR=127.0.0.1:8080` and put Nginx or a
Cloudflare tunnel in front for HTTPS. Back up the `.db` file and `PUBLISH_DIR`.

## API
All `/api/*` routes except health, register and login need `Authorization: Bearer <token>`.
Errors: `{"error":{"code":"...","message":"..."}}`.

| Method | Path | Purpose |
|---|---|---|
| GET | /api/health | liveness |
| POST | /api/auth/register | `{email,password,display_name}` -> `{token,user}` |
| POST | /api/auth/login | `{email,password}` -> `{token,user}` |
| GET | /api/auth/me | current user |
| GET/POST | /api/projects | list / create `{name,description?}` |
| GET/PUT/DELETE | /api/projects/:id | read / update / delete |
| GET/POST | /api/projects/:id/websites | list / create `{title,structure?}` |
| GET/PUT/DELETE | /api/websites/:id | load / save `{title?,structure?}` / delete |
| GET | /api/templates, /api/templates/:id | templates |
| POST | /api/templates/:id/use | `{project_id,title?}` -> new website |
| POST/DELETE | /api/websites/:id/publish | publish to `/sites/<slug>` / unpublish |
| GET | /sites/:slug | public published page |
| GET/POST | /api/projects/:id/domains | list / add `{domain}` |
| DELETE | /api/domains/:id | remove domain |
| POST | /api/domains/:id/verify | checks DNS TXT `_navix-verify.<domain>` = token (via DNS-over-HTTPS) |
| GET/POST | /api/projects/:id/files | list / upload (raw image body, `?name=photo.png`, max 5 MB, 100 MB per project) |
| DELETE | /api/files/:id | delete upload |
| GET | /files/:id | public image |
| POST | /api/ai/generate | `{prompt}` -> `{structure}` (needs `AI_API_KEY`) |

### Structure JSON
```json
{"version":1,"components":[
 {"id":"nav-1","type":"navigation","props":{"brand":"Shop","links":[{"label":"Contact","href":"#contact"}]}},
 {"id":"h-1","type":"header","props":{"text":"Hello","subtitle":"Welcome"}},
 {"id":"s-1","type":"section","props":{"anchor":"contact"},"children":[
   {"id":"t-1","type":"text","props":{"text":"Contact us","tag":"h2"}},
   {"id":"i-1","type":"image","props":{"src":"https://example.com/a.jpg","alt":"A"}},
   {"id":"b-1","type":"button","props":{"label":"Email","href":"mailto:me@example.com"}}]},
 {"id":"f-1","type":"footer","props":{"text":"Copyright"}}]}
```
Types: header, navigation, text, image, button, footer, section, container (only section/container take `children`).
Limits: 500 components, depth 8, 2 MB body. Output is HTML-escaped; only http(s), mailto, `#` and `/` URLs survive.

### Example requests
```
curl -X POST localhost:8080/api/auth/register -H 'content-type: application/json' \
  -d '{"email":"me@example.com","password":"a-long-password","display_name":"Navish"}'
TOKEN=...   # from the response
curl -X POST localhost:8080/api/projects -H "authorization: Bearer $TOKEN" \
  -H 'content-type: application/json' -d '{"name":"My shop"}'
curl -X POST localhost:8080/api/templates/starter-landing/use -H "authorization: Bearer $TOKEN" \
  -H 'content-type: application/json' -d '{"project_id":"<PROJECT_ID>"}'
curl -X POST localhost:8080/api/websites/<WEBSITE_ID>/publish -H "authorization: Bearer $TOKEN"
```

## Editor
Open http://127.0.0.1:8080 : register, create a project, then create a blank site, use a template or
generate one with AI. In the editor drag components from the left (or click to add), drag items on the
canvas to reorder or nest them inside Section/Container, edit them in the right panel. Ctrl+S saves,
Ctrl+Z undoes, Publish saves and gives you the public link. The JSON tab shows the saved structure.

## Custom domains
1. Add the domain in the project page. It shows a TXT record name and value; add it at your DNS host and press Verify.
2. Point the domain's A/CNAME at your server (or Cloudflare tunnel). Verified domains serve that project's most recently published site at `/`.
3. HTTPS: terminate TLS in front, e.g. Caddy (automatic certificates):
   ```
   mysite.example { reverse_proxy 127.0.0.1:8080 }
   ```
   or Nginx with certbot, passing `Host`, `X-Forwarded-For` and `X-Real-IP`. The backend does not edit Nginx/Caddy configs itself.
   Your proxy must overwrite `X-Forwarded-For`, otherwise the sign-up rate limit can be bypassed.

## Rate limits
Login: 5 failed attempts per email per 15 minutes. Sign-up: 10 per address per hour. In-memory, reset on restart.

## Known limits / next ideas
- PostgreSQL: swap the `Pool` alias in `src/database/mod.rs` and the sqlx feature; migrations are portable SQL.
- One published page per website; custom domains serve the project's latest published site (no per-path routing yet).
- The editor loads Bootstrap from a CDN; self-host it if you need offline use.
- Cargo.lock pins some crates for Rust 1.75; on current Rust you can `cargo update`.
