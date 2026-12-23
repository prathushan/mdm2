# SFT MDM — Project Handoff & Operations Guide

> Everything needed to understand, run, enroll, manage, and continue this project.
> Written for a future maintainer (human or another Claude session) picking this up cold.

---

## 1. What this project is

**SFT MDM** is a self-hosted Mobile Device Management server for **Macs, iPhones/iPads, and Windows PCs**.

It is a **rebrand/fork of the open-source [OMDM](https://github.com/Benicio-vonFelten/omdm)** project
(MIT, © Benicio von Felten). The code logic is **byte-for-byte identical to OMDM** after branding is
normalized — only names, branding, version, docs, and a couple of clearly-marked test toggles differ.

- **Location:** `~/Desktop/sft-mdm`
- **Stack:** Python/FastAPI app + [NanoMDM](https://github.com/micromdm/nanomdm) (Apple MDM protocol) +
  [micromdm/scep](https://github.com/micromdm/scep) (device certs). Normally runs via Docker Compose;
  **here it runs natively with no Docker** (see §5).
- **License:** MIT. `LICENSE` keeps OMDM's original copyright + adds SFT MDM's. `NOTICE.md` credits OMDM and
  all third parties (NanoMDM, scep, DB-IP CC BY 4.0, py_webauthn, FastAPI…). **Do not strip these** — the
  MIT and CC-BY licenses require attribution.

### Provenance / the rebrand approach
Done with an anchored search-and-replace across the whole tree (careful not to corrupt `NANOMDM_`/`nanomdm`,
which *contain* the substrings `OMDM_`/`omdm`):
- Python package `app/mdmapp/` → **`app/sftmdm/`**; CLI `cli/omdm` → **`cli/sftmdm`**
- `OMDM`/`omdm` → `SFT MDM`/`sftmdm`; author/domain/repo URL/`ghcr.io` image names → SFT MDM's
- Env vars `OMDM_VERSION`/`OMDM_BUILD`/`OMDM_SHARED_SECRETS` → `SFT_*`
- **Kept** the generic `MDM_*` env prefix and the third-party `NANOMDM_*`/`SCEP_*`/`WEBHOOK_HMAC_KEY` vars
  (renaming those breaks the upstream containers; `MDM_` is a generic acronym, not an OMDM trace)
- Version reset to **1.0.0**; org-name default set to `"SFT"` (so titles read "SFT MDM", not "SFT MDM MDM")

Parity was verified with a normalize-then-diff script: the only non-branding differences are the three
test toggles below + license/version/docs. Upstream's own 40-test suite passes unchanged.

---

## 2. Architecture

```
                          ┌───────────── this Mac = SFT MDM server (192.168.1.10) ─────────────┐
Managed Macs ── HTTPS ──► │  Caddy :443 (TLS, mkcert cert)                                     │
(enroll/mdm/scep)         │     ├─ /scep          → scepserver :8081  (device cert CA)         │
                          │     ├─ /mdm            → nanomdm :9000     (Apple MDM protocol)     │
                          │     ├─ /enroll /pkg /static /healthz → app :8000                    │
                          │     └─ /admin (LAN only)              → app :8000                    │
                          │  app (FastAPI/uvicorn) :8000  ──webhook/DDM (HMAC)──► itself         │
                          │  nanomdm :9000 ──push──► Apple APNs (needs push cert) ──► devices    │
                          └────────────────────────────────────────────────────────────────────┘
```

**Ports:** app `8000`, nanomdm `9000`, scep `8081`, Caddy `443` (+ 80 redirect).
The app also binds `0.0.0.0:8000` directly (handy for local curl; **but see the Origin gotcha in §9**).

---

## 3. Repository layout (key paths)

```
app/sftmdm/            # the FastAPI app (31 modules). Entry: sftmdm.web:app
  web.py               #   routing, enrollment, /mdm proxy, device actions, package upload
  security.py          #   auth (argon2id + TOTP), sessions, CSRF, LAN check  [has MDM_DISABLE_2FA toggle]
  commands.py          #   builds MDM commands (lock/restart/install_package/…)
  webhook.py ddm.py    #   process device check-ins (HMAC-verified)
  windows.py           #   Windows OMA-DM/enterprise enrollment (no NanoMDM needed for Windows)
  apns.py              #   push-cert upload  (POST /admin/apns)
  profiles.py          #   builds .mobileconfig enrollment + config profiles
  config.py            #   all settings from env; VERSION, base_url, org_name
cli/sftmdm             # standalone REST-API CLI (python, no deps)
deploy/compose.yml     # the real Docker deployment (Caddy + app + scep + nanomdm)
docker-compose.yml     # install.sh variant (own nginx)
LICENSE NOTICE.md      # MIT + third-party attribution (keep!)

# ---- added for the local no-Docker setup (NOT part of upstream; gitignored data) ----
run-local.sh           # start the app (uvicorn :8000), writes .env.local on first run
local-stack.sh         # start|stop|status native nanomdm + scepserver
run-proxy.sh           # start Caddy TLS reverse proxy on :443 (needs sudo)
Caddyfile.local        # Caddy config (mirrors deploy/compose.yml routing, static mkcert cert)
HANDOFF.md             # this file

# ---- runtime state (gitignored: data/, .env.local, LOCAL-ADMIN.txt, .venv-run/) ----
.env.local             # MDM_PUBLIC_HOST, secrets, test flags, NANOMDM_URL, SCEP_CA_SHA1
LOCAL-ADMIN.txt        # admin login + TOTP secret (test box)
.venv-run/             # python venv (see cbor2 caveat §12)
data/bin/              # nanomdm, scepserver, caddy, mkcert, scep-verify-local.sh
data/scep/             # device CA: ca.pem + ca.key
data/mkcert-ca/        # TLS CA: rootCA.pem (trust on clients) + rootCA-key.pem
data/tls/              # Caddy's leaf cert.pem + key.pem for 192.168.1.10
data/apns/             # push.key + push.pem (Apple push cert)  ← keep safe, yearly renewal
data/app/mdm.sqlite    # the database (devices, commands, packages, admins…)
data/nanomdm/          # nanomdm storage   data/logs/ = scep.log, nanomdm.log
```

---

## 4. Host facts (this machine)
- **Server Mac:** macOS 12.7.6 (Monterey), **Intel (x86_64)**, LAN IP **192.168.1.10**, no Docker.
- All downloaded binaries (nanomdm/scep/caddy/mkcert/mdmctl) are darwin-amd64; quarantine cleared with `xattr -d com.apple.quarantine`.

---

## 5. How to run it locally (no Docker) — from scratch

> If `~/Desktop/sft-mdm` already has `.env.local` and `data/`, just do the "Start everything" box.

### One-time setup
1. **Python deps** (⚠ see §12 — `cbor2 6.x` needs a Rust toolchain this Mac lacks):
   ```bash
   cd ~/Desktop/sft-mdm
   python3 -m venv .venv-run && . .venv-run/bin/activate
   pip install --upgrade pip
   # shipped requirements.txt is unchanged; for THIS machine use compatible wheels:
   grep -vE '^cbor2|^webauthn' app/requirements.txt > /tmp/req.txt
   printf 'cbor2==5.9.0\nwebauthn==2.5.2\n' >> /tmp/req.txt
   pip install -r /tmp/req.txt --only-binary=cbor2
   ```
2. **Native NanoMDM + SCEP binaries** already in `data/bin/`. If missing, download:
   - nanomdm `v0.9.0` darwin-amd64, scepserver `v2.3.0` darwin-amd64 (from micromdm GitHub releases),
     then `xattr -d com.apple.quarantine <file>` and `chmod +x`.
   - SCEP CA init (once): `data/bin/scepserver ca -init -depot data/scep -organization "SFT MDM Lab" -common_name "SFT MDM Lab device CA" -country CH -years 20`
3. **TLS (mkcert + Caddy):** `mkcert` + `caddy` binaries in `data/bin/`.
   ```bash
   CAROOT="$PWD/data/mkcert-ca" data/bin/mkcert -cert-file data/tls/cert.pem -key-file data/tls/key.pem 192.168.1.10 localhost 127.0.0.1
   CAROOT="$PWD/data/mkcert-ca" data/bin/mkcert -install     # trusts the CA on THIS Mac (needs password)
   ```

### Start everything
```bash
cd ~/Desktop/sft-mdm
./local-stack.sh start           # nanomdm :9000 + scepserver :8081  (logs: data/logs/)
PORT=8000 ./run-local.sh         # the app on :8000  (prints the first-run setup code)
sudo ./run-proxy.sh              # Caddy HTTPS on :443  (leave running; allow 'caddy' in the macOS firewall)
```
Stop: `pkill -f "uvicorn sftmdm.web:app"` · `./local-stack.sh stop` · `sudo ./run-proxy.sh stop`

`.env.local` (auto-written by `run-local.sh`) holds: `MDM_PUBLIC_HOST=192.168.1.10`, the 4 secrets,
`NANOMDM_URL=http://127.0.0.1:9000`, `SCEP_CA_SHA1`, and the **test flags** (§10).

### First-run admin
- Open **`https://192.168.1.10/admin`** (NOT localhost — see §9) → it redirects to `/setup` on first run.
- Enter the **setup code** from the app log, create the first admin (password ≥12 chars), scan the TOTP QR.
- Current test admin creds are in **`LOCAL-ADMIN.txt`** (`admin` / `<admin password — see LOCAL-ADMIN.txt>`; 2FA disabled, see §10).

---

## 6. Apple MDM push certificate (required to enroll Apple devices)

The app refuses to generate an enrollment profile until a push cert is uploaded. **Already done** here —
topic `com.apple.mgmt.External.7d375ab5-42d5-4d48-851c-3b208602d5ce`, files in `data/apns/` (`push.key` + `push.pem`).

**How it was obtained (free) — repeat this for renewal (yearly, same Apple ID + same `push.key`):**
1. A plain push CSR + key (no vendor stuff needed on our side):
   ```bash
   openssl req -new -newkey rsa:2048 -nodes -keyout push.key -out push.csr \
     -subj "/C=US/O=Softscripts/CN=SFT MDM APNs Push/emailAddress=you@example.com"
   ```
2. **mdmcert.download** (the free community vendor-signing service) — **new flow** (the old `mdmctl` API is
   deprecated): sign in with **GitHub/GitLab**, register your **organization** (it's for orgs, not personal
   devices), upload `push.csr` on the **/sign** page, download the signed bundle (`apns_push.plist.b64.req`).
3. **identity.apple.com** (Apple Push Certificates Portal) → sign in with your Apple ID → Create a
   Certificate → upload the signed bundle → download **`MDM_…pem`**.
4. In SFT MDM admin → **Admins → Apple push certificate** → upload the `.pem` + `push.key`.
   (Programmatic equivalent: `POST /admin/apns` multipart fields `cert`, `key`, `csrf`.)

> For a **product shipped to clients**, get your **own** Apple MDM-vendor certificate (a standard $99/yr
> Apple Developer account now suffices) so you don't depend on the community service.

---

## 7. How to enroll a Mac

**Per device, in this order (order matters!):**
1. **Trust the TLS CA on the target Mac** — copy `data/mkcert-ca/rootCA.pem` over, then:
   ```bash
   sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain ~/Downloads/rootCA.pem
   ```
   Verify: `https://192.168.1.10/healthz` loads in Safari with a **clean padlock**.
   ⚠ **If you skip this, the profile install fails with "Unable to contact the SCEP server"** — the SCEP
   client does strict TLS (a browser will let you click through the warning to download, SCEP won't).
2. **Create an enrollment link** in admin → **Enroll** (or `POST /admin/enroll` with a `label`).
   Each link is **single-use** (the profile download consumes it) — generate a fresh one per device/attempt.
3. On the target Mac, open the link `https://192.168.1.10/enroll/<token>`, download `enroll.mobileconfig`,
   install it:
   - macOS 13+ (System Settings): **General → Device Management → Install**
   - macOS 12 and older (System Preferences): **Profiles pane → Install** (or double-click the file)
4. The Mac does SCEP (gets its identity cert) + MDM check-in, then appears on the **dashboard** as *pending*.
   **Approve** it (device page → Approve) to manage it.

**Windows:** uses the app's own OMA-DM endpoints (no NanoMDM); enroll with a one-time code from admin → Enroll.

---

## 8. How to deploy an app (macOS)

Mac apps install via Apple's `InstallEnterpriseApplication` from a **flat `.pkg`**:
1. Admin → **Apps/Packages** → upload a `.pkg` with name + bundle id + version (`POST /admin/packages`;
   the file must be a flat **xar** pkg — `pkgbuild`/`productbuild` output).
2. Deploy to a device (device page → Install, or `POST /admin/devices/<udid>/install` field `package=<id>`).
3. The Mac downloads it from `https://192.168.1.10/pkg/<token>/<file>` over trusted HTTPS and installs.

**Three hard requirements (learned the hard way, see §11):**
- The Mac must be **SUPERVISED**. Link-enrollment auto-supervises on **macOS 11+** only.
- The `.pkg` must be **signed + notarized** (Developer ID Installer). Unsigned pkgs are silently rejected.
- `InstallAsManaged: true` (what the app sends) requires **macOS 11+**.

✅ Verified working: **Zoom** (`ZoomInstallerIT.pkg`, signed+notarized) installed on a supervised macOS-12 MacBook Air.
❌ Fails on the 2012 Catalina (10.15) Mac — unsupervised, and that hardware can't run macOS 11 to get supervised.

---

## 9. Managing devices + the Origin gotcha

Device actions (device page): **refresh inventory, lock, restart, shut down, erase, unenroll**, deploy
profiles/Wi-Fi/packages. Lock/erase on Macs generate a **6-digit PIN** the app shows you — **save it**, it's
the only way to unlock. Erase/unenroll/custom-commands need a fresh 2FA code (unless 2FA is disabled, §10).

> ⚠ **Origin / "Forbidden" gotcha:** every state-changing admin POST requires the request `Origin` to equal
> `base_url` = `https://192.168.1.10`. If you open the admin at **`http://localhost:8000`** you can *view*
> pages and *log in*, but every action button returns **403 Forbidden**. **Always use `https://192.168.1.10/admin`**.
> (curl has no Origin header, so scripts bypass this — that's why the CLI/automation works from localhost.)

REST API / CLI: create a token in admin → Admins → API tokens; `cli/sftmdm login`. LAN-only, bearer auth.
Erase/unenroll/custom-commands are deliberately web-UI-only.

---

## 10. ⚠ Test-mode shortcuts — REVERT before any real/production use

These were added at the user's request for local testing. All default **off** in code; enabled via `.env.local`.
- **`MDM_DISABLE_2FA=1`** — skips TOTP for login + sensitive-action re-auth. Implemented as an env-gated
  toggle in `security.py` (`DISABLE_2FA`) + `web.py` (jinja global) + `login.html` (hides the 2FA field).
  Code default is off; the flag in `.env.local` turns it on. **Remove the flag to restore 2FA.**
- **`MDM_INSECURE_COOKIES=1`** — lets the session cookie work over plain HTTP. Remove for secure cookies.
- **`LOCAL-ADMIN.txt`** — plaintext admin creds. The password `<admin password — see LOCAL-ADMIN.txt>` is **below the app's 12-char
  minimum** and was written directly into the DB (argon2id) bypassing the policy. Not for production.
- **`MDM_OFFLINE=1`** — skips external GeoIP/release-check downloads (fine to keep for a LAN lab).

Everything else is faithful to OMDM. `commands.py` is at parity (the temporary `InstallAsManaged` edit was reverted).

---

## 11. Gotchas & lessons learned (read this before debugging)

| Symptom | Cause | Fix |
|---|---|---|
| App deploy "Acknowledged" but never installs | **Mac not supervised** (app install needs supervision) | Use a **macOS 11+** Mac (auto-supervises on link enroll), or supervise via Apple Configurator/ABM |
| Unsigned `.pkg` install silently fails | Apple requires signed+notarized pkgs | Sign with Developer ID Installer (or use a vendor's signed pkg) |
| "Profile installation failed — Unable to contact the SCEP server" | **CA not trusted** on that Mac | `security add-trusted-cert` the `rootCA.pem` **before** installing the profile |
| Action buttons return **403 Forbidden** | Browsing via `localhost:8000` (Origin ≠ base_url) | Use **`https://192.168.1.10/admin`** |
| `pip install` fails on `cbor2`/`cryptography` | `cbor2 6.x`/`cryptography` need a **Rust compiler** this Mac lacks | Use `cbor2==5.9.0` + `webauthn==2.5.2` wheels for the local run (shipped reqs unchanged) |
| mdmcert.download `mdmctl` → "API deprecated" | Old automated API retired | Use the **new web flow** (GitHub login + /sign page), §6 |
| Enroll link 404 on second use | Links are **single-use** | Generate a fresh one |
| Title shows "SFT MDM MDM" | org_name default + " MDM" suffix | org default set to `"SFT"` (already fixed) |
| `InstallAsManaged` never installs on Catalina | That key needs macOS 11+ | N/A on 10.15; use macOS 11+ |
| `OMDM_`/`omdm` rename corrupting `NANOMDM_`/`nanomdm` | substring overlap | use anchored regex (lookbehind) — already handled |

**Enrolled devices on record:**
- `softscripts's MacBook Pro` — MacBookPro9,2 (2012), macOS 10.15.8, **unsupervised** → no app installs.
- `Admin's MacBook Air` — macOS 12.7.6, **supervised** → **Zoom installed successfully** ✅.

---

## 12. Dependency note (important for re-running here)
Shipped `app/requirements.txt` pins `cbor2==6.3.0` + `webauthn==3.0.1`. On this Mac those need a Rust
toolchain to build (no prebuilt wheel), so the **local** `.venv-run` uses `cbor2==5.9.0` + `webauthn==2.5.2`
(wheels). The WebAuthn API the app uses is stable across these. **Do not "fix" requirements.txt** — it's
correct for normal machines/CI; only the local venv deviates.

---

## 13. Production / going-further checklist
- [ ] Revert all §10 test flags; set a strong 12+ char admin password via the normal flow.
- [ ] Use a real domain + real TLS (Let's Encrypt via `deploy/compose.yml`'s Caddy), not mkcert + an IP.
- [ ] Get your **own Apple MDM-vendor cert** instead of the community push cert.
- [ ] Run the real **Docker** stack (`deploy/compose.yml`) rather than the native binaries — and publish your
      own `ghcr.io/sft-mdm/sft-mdm-{app,scep,nanomdm}` images (CI in `.github/workflows/images.yml`).
- [ ] Restrict `MDM_ADMIN_NETS`; keep `/admin` off the public internet.
- [ ] Make the initial `git` commit (repo is `git init`'d, **no commits yet**).
- [ ] Clean up test artifacts: `Zoom.pkg` (369MB), `SFT-MDM-Test*.pkg`, and their rows in Apps/Packages.

---

## 14. Quick command reference
```bash
# start / stop
PORT=8000 ./run-local.sh                 # app
./local-stack.sh start|stop|status       # nanomdm + scep
sudo ./run-proxy.sh                       # Caddy TLS :443
pkill -f "uvicorn sftmdm.web:app"         # stop app

# admin login (scriptable; no Origin header so no 403)
curl -s -c j -X POST http://localhost:8000/admin/login \
  --data-urlencode username=admin --data-urlencode password='<admin password — see LOCAL-ADMIN.txt>'

# fresh enroll link
#   admin UI → Enroll, or POST /admin/enroll (field: label, needs csrf)

# inspect the DB
python3 -c "import sqlite3;c=sqlite3.connect('data/app/mdm.sqlite');[print(r) for r in c.execute('SELECT name,model,os_version,status FROM devices')]"

# logs
tail -f data/logs/nanomdm.log data/logs/scep.log
```

---

*Attribution: SFT MDM is a derivative of OMDM (MIT, © Benicio von Felten). Keep `LICENSE` + `NOTICE.md`.*
