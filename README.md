# truenas_homelab

Compose stacks for a TrueNAS SCALE (25.10) box, run as TrueNAS **custom apps**.
Companion to [docker_homelab](https://github.com/danielnolan/docker_homelab),
which covers the Docker hosts managed by Komodo.

Nothing site-specific is in git: the domain, time zone and pool path come from
`site.env`, IP allowlists from `traefik/dynamic/allowlists.yaml`, and secrets
from per-app files, all gitignored, each with an `.example` or a recipe below.

## Apps

| App | URL | Allowlist | What |
|---|---|---|---|
| traefik | `traefik.<domain>` | trusted + login | Reverse proxy, wildcard cert (Cloudflare DNS-01), file provider only (no docker.sock) |
| immich | `immich.<domain>` | trusted | Photos |
| radicale | `dav.<domain>` | dav-clients | CalDAV/CardDAV (shared family calendar) |
| rest-server | `restic.<domain>/<user>/` | restic-clients | restic repos for other hosts; `--private-repos`, one folder per client in `backups/restic` |
| webdav | `webdav.<domain>` | trusted | Phone backups (e.g. Seedvault) into `backups/seedvault` |
| backrest | `backrest.<domain>` | home-only | restic UI: offsite backups of the NAS's own data to B2 |
| host-metrics | `traefik.<domain>/scrape/<exporter>/metrics` | scrape-allow | node-exporter, cAdvisor, smartctl-exporter for an external Prometheus/vmagent |
| TrueNAS UI | `truenas.<domain>` | home-only | Traefik in front of the UI on :8443 |

Every app publishes on 127.0.0.1 only; Traefik (host networking, so it sees
real client IPs) is the only way in, and every route has an IP allowlist.
Each app has a `*-health` route (an unauthenticated page) so an uptime monitor
can check it without being allowed into the app itself.

## Setup

1. Clone this repo as a dataset on the SSD pool, `${APPS}/docker` (each app dir can be
   its own child dataset).
2. `cp site.env.example site.env` and fill in `DOMAIN`, `TZ`, `POOL` (big files) and
   `APPS` (SSD pool for app data; the same as `POOL` if there is only one).
3. Traefik:
   - `cp traefik/traefik.yaml.example traefik/traefik.yaml`: ACME email and
     cert domain (static config can't read env vars).
   - `cp traefik/dynamic/allowlists.yaml.example traefik/dynamic/allowlists.yaml`:
     your networks.
   - `traefik/.env`: `CF_DNS_API_TOKEN=` (Cloudflare, Zone:DNS:Edit).
   - `traefik/dynamic/auth.yaml`: `traefik-auth` basicAuth middleware for the dashboard.
   - `traefik/acme/` owned by root, `acme.json` empty, mode 600.
   - Move the TrueNAS UI off 80/443 (e.g. 8080/8443) first.
4. The other secret files (see below).
5. Install each app (Apps > Discover > Custom App > Install via YAML):

   ```yaml
   include:
     - path: /mnt/<apps-pool>/docker/<app>/compose.yaml
       env_file: /mnt/<apps-pool>/docker/site.env
   ```

   `env_file` here only fills the `${...}` in the compose file; nothing in it
   reaches the containers unless a compose file passes it on.

Changes: edit, then restart the app (TrueNAS 25.10 has no `app.restart`:
`midclt call -j app.stop <app>` then `app.start`, or Stop/Start in the UI).
Traefik's `dynamic/` reloads on its own. Renovate lists image updates on the
"Image updates" issue (see `renovate.json`).

## Backups to B2

Two paths, split by whether the data is already encrypted when it arrives:

- **`${POOL}/backups`** (one dataset, no child datasets) holds what other devices back up here,
  encrypted on the device: `restic/<client>/` (rest-server) and `seedvault/<user>/` (WebDAV).
  One TrueNAS **Cloud Sync** task mirrors it to its own B2 bucket as is: PUSH, mode SYNC, daily,
  "Take Snapshot" on (it syncs from a snapshot, so no half-written repo is copied; the option needs
  a dataset without children), exclude `restic/*/locks/**` (restic's short-lived lock files: copied ones would
  make a restore from B2 need `restic unlock`). A restic repo in the bucket opens directly:
  `restic -r b2:<bucket>:restic/<client> snapshots`.
  - Bucket: keep all versions, lifecycle rule deleting hidden versions after 30 days, and
    **Object Lock** (enable it when creating the bucket) with a default retention of 30 days in
    compliance mode, set once the first runs are clean: nobody, not even the account owner, can
    delete a version early, so a compromised NAS or account can't wipe the copy.
  - Key: a normal Read and Write application key limited to that bucket (B2 web UI). TrueNAS
    25.10's rclone logs in through B2 API v1, so test the credential (Cloud Sync → list buckets)
    before relying on it: keys made by the current `b2` CLI only work through API v4.
  - Healthchecks.io: pre-script `curl -fsS -m 10 <ping-url>/start`, post-script
    `curl -fsS -m 10 <ping-url>`.
  - Only already-encrypted backups go here. Anything readable (FTP drops, app data) goes
    through Backrest instead.
  - New restic client: an htpasswd line (`restic init` creates its folder, since the rest-server
    user owns `backups/restic`). New WebDAV user: a `config.yml` entry and a folder owned by 568.
- **Everything else** (app data, photos, shares, FTP): Backrest plans to B2, which encrypt it.

Keep each app's data under `${APPS}/docker/<app>` (a folder or a child dataset): a recursive snapshot
task on `docker`, a recursive replication task and one Backrest plan over the whole `docker` folder
(with excludes for caches) then cover new apps without any per-app setup. Data in a new top-level
dataset needs its own snapshot task, replication source and Backrest plan.

Backrest sees `POOL` as `/userdata` and `APPS` as `/userdata-apps`. Exclude raw database files from the
`docker` plan (Immich's `postgres`): the nightly dumps in the Immich library, which has its own plan,
are the database backup. Immich's library (originals, dumps) stays in `${POOL}/docker/immich/library`.

## Secret and local files (gitignored)

- `site.env`, `traefik/traefik.yaml`, `traefik/dynamic/allowlists.yaml`: from the `.example` files
- `traefik/.env`, `traefik/dynamic/auth.yaml`, `traefik/acme/acme.json`: see Setup
- `immich/.env`: `DB_PASSWORD`, `POSTGRES_PASSWORD`
- `radicale/config/users`: bcrypt htpasswd (`radicale/radicale-passwd.sh <user>` resets one)
- `rest-server/config/.htpasswd`: bcrypt entry per client (user = repo dir name), owned by the
  repos' owner (compose `user:`), mode 600
- `backrest/backrest/`: Backrest config (holds repo passwords) and data
  (`backrest/backrest-passwd.sh <user>` sets or resets the UI login)
- `webdav/config/config.yml`: users + bcrypt hashes, group `apps` (568), mode 640;
  every user needs a *valid* bcrypt hash or the server won't start (`webdav/webdav-passwd.sh <user>`)
- `host-metrics/.hc-ping-url`: Healthchecks.io ping URL, mode 600
- `update-notify/.discord-webhook`: Discord webhook URL, mode 600 (`.state` = last seen updates)

Back these up (e.g. a Backrest plan over the repo dataset): the secrets that
aren't hashes (Immich DB password, Backrest repo passwords) can't be regenerated.

## Cron jobs (TrueNAS System > Advanced > Cron Jobs, as the admin user)

- every 5 min `host-metrics/zpool-textfile.sh`: pool size, capacity, errors and last scrub for
  node-exporter's textfile collector
- every 5 min `host-metrics/hc-ping.sh`: Healthchecks.io heartbeat, fails with `zpool status -x`
  when a pool is unhealthy
- daily `update-notify/update-notify.sh`: Discord message when TrueNAS flags a newer image for an
  app (the Apps UI badge; custom apps never raise an alert for it)

## Gotchas

- **Editing app files as the admin user:** `sed -i` (or any write-to-temp-and-rename) replaces the
  file and drops its group, so a container reading it as `apps` (568) gets "permission denied".
  Edit in place (`... > tmp && cat tmp > file`) and check `ls -ln`. `app.start` reports success
  even when the container dies at once.
- **Traefik as root with only NET_BIND_SERVICE** has no DAC override: it can only read files that are
  root-owned or world-readable (`acme/`, `dynamic/*.yaml`).
- **Large Immich uploads:** Traefik v3's 60 s default readTimeout breaks them; `traefik.yaml` raises it.
- **Firewall-intercepted DNS:** if your router intercepts port-53 DNS, Traefik's ACME propagation check
  sees stale answers; `traefik.yaml.example` disables it and waits instead.
- **cAdvisor on TrueNAS:** Docker's data root is `/mnt/.ix-apps/docker`, and the image healthcheck asks
  `localhost` (::1) while cAdvisor listens on 127.0.0.1, so the compose file overrides it.
- **Self-signed cert for the TrueNAS UI/FTP:** TrueNAS 25.10 can't create one; make it with
  `openssl req -x509 ... -addext basicConstraints=critical,CA:FALSE` (otherwise TrueNAS treats it as a
  CA and refuses it) and import it.
