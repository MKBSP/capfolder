# Hosting signing (relay.capfolder.com)

## Google Cloud Run (from December 2026)
The relay and Documenso run on Cloud Run, and the database runs on Neon. Nothing depends on a laptop being awake.
Everything is in Mads's **personal** Google Cloud: account madskbsp@gmail.com, gcloud configuration `capfolder`,
project `capfolder-signing`, region `europe-west1`. Never use the default gcloud configuration, which is the
ComparaJá work account. `cloud.sh` checks this before every deploy.

| Part | Where | Billing |
|---|---|---|
| Documenso (`sign.capfolder.com`) | Cloud Run service `documenso` | 0 to 1 instance, instance-based (its emails go out in background jobs) |
| relay (`relay.capfolder.com`) | Cloud Run service `relay` | 0 to 1 instance, request-based |
| Postgres | Neon, organization Capfolder, project `capfolder-signing` (Frankfurt, Postgres 15) | Free: 100 CU-hours and 1 GB |
| Relay `data/` (pings, `plans.json`, `counts.json`, `PAUSED`) | bucket `gs://capfolder-signing-relay-data` | a few cents at most |
| Secrets | Secret Manager: `documenso-env`, `documenso-cert`, `relay-env` | free (up to 6) |
| Deleting old envelopes | Cloud Run job `purge`, started by Cloud Scheduler `purge-daily` at 03:30 UTC | free |

**Cost:** €0 within the free tiers. A budget alert emails madskbsp@gmail.com once the project goes above €1.
**Cold start:** the first request after a quiet period waits a few seconds while the instance starts.

**Deploy:** run `./cloud.sh relay` after changing `src/` (this also updates the purge job), or `./cloud.sh documenso`
after changing Documenso's version or settings.

**Day to day.** Always pass `--configuration=capfolder`:
| | |
|---|---|
| Pause sending | `echo paused \| gcloud storage cp - gs://capfolder-signing-relay-data/PAUSED --configuration=capfolder` |
| Resume sending | `gcloud storage rm gs://capfolder-signing-relay-data/PAUSED --configuration=capfolder` |
| Pro accounts | download `plans.json` from the bucket, edit it, upload it again (no restart) |
| Logs | Cloud Console → Cloud Run → service → Logs |
| Pings for the dashboard | `gcloud storage cp gs://capfolder-signing-relay-data/pings.jsonl . --configuration=capfolder` |

**Change a secret:**
1. Write the new env file.
2. Run `gcloud secrets versions add relay-env --data-file=FILE --configuration=capfolder`.
3. Deploy again, so the service picks up the new version.
4. Disable the old version: only 6 versions are free.

**Domains:** Cloud Run domain mappings point both names at `ghs.googlehosted.com`. In Cloudflare they're CNAMEs set
to **DNS only** (grey cloud): Google issues the certificates and needs to see the real client IP. The relay's per-IP
limits use the last `X-Forwarded-For` hop, which Google sets; tested Dec 12 with spoofed headers.
If a certificate stays "pending" after DNS is right, Google may be on a 24-hour retry: delete and recreate the
mapping (`gcloud beta run domain-mappings delete/create --domain=… --region=europe-west1 --configuration=capfolder`).
Done on Dec 14; both certificates arrived within 30 minutes.

**Known limits:**
- Login codes and per-IP limits live in memory. When an idle instance stops, they reset: an unused code has to be
  asked for again.
- Fair-use counts (`data/counts.json`) survive restarts. That's why the relay runs one instance at most.
- Uploaded PDFs live in Postgres, which has 1 GB on the free plan. Envelopes are deleted after 7 to 30 days.

### Moving from the laptop (one time, done Dec 13–14, 2026)
Signing is offline for about 30 to 60 minutes, mostly while Google issues the certificates. The laptop's database
volume (`capfolder-signing_database`) is kept as a backup of the state at the move.
1. On the laptop, stop everything except the database:
   `docker compose --env-file .host/host.env -f compose.host.yml --profile tunnel stop tunnel relay documenso`
2. Copy the database into Neon:
   - empty it: `DROP SCHEMA public CASCADE; CREATE SCHEMA public;`
   - copy: `pg_dump --no-owner --no-privileges | psql "<neon direct URL>"`
   - Get the Neon URL with `neon connection-string --project-id little-art-97662908 --database-name documenso --role-name documenso`.
3. Copy the relay's files into the bucket: `pings.jsonl` (from the relay-data volume) and `.host/plans/plans.json`.
4. Deploy both services with the real addresses: `./cloud.sh documenso && ./cloud.sh relay`.
5. Cloudflare:
   - Zero Trust → Tunnels → `capfolder-signing`: remove the two public hostnames.
   - DNS: add `relay` and `sign` as CNAMEs to `ghs.googlehosted.com`, set to **DNS only**.
6. When `https://relay.capfolder.com/health` and `https://sign.capfolder.com/api/health` answer, send yourself a test
   document from the app.
7. Shut the laptop stack down with `./host.sh down`. Keep the `.host/` backup: the encryption keys and certificate
   are also in Secret Manager, but that backup is the second copy.

## The laptop (until December 2026)
Runs Documenso, its database, the relay and a Cloudflare Tunnel with Docker, on any computer: a laptop for the beta, a
server later (same files). Nothing is opened on your network; Cloudflare carries the traffic through the tunnel.

| Address | Goes to |
|---|---|
| `https://relay.<domain>` | the relay (the desktop app talks to this) |
| `https://sign.<domain>` | Documenso's signing page (investors open this from their email) |

Cost: €0 (Cloudflare Tunnel and Resend's free plan: 3,000 emails a month, 100 a day).

## Before you start
- Docker Desktop installed and running. In its settings, turn on **Start Docker Desktop when you sign in**.
- Your domain's DNS on Cloudflare (status **Active**).

## 1. Email: Resend
1. Sign up at resend.com.
2. **Domains → Add domain →** your domain (e.g. `capfolder.com`), region EU.
3. Add the DNS records it shows. Resend's **Auto configure** button adds them in Cloudflare for you; otherwise copy each record into Cloudflare → DNS → Records. Wait for **Verified**.
4. **API Keys → Create API key**, permission **Sending access**, your domain. Copy it (starts with `re_`); it's shown once.

## 2. Settings and secrets
```
cd apps/relay/docker
./host-setup.sh      # asks for the domain, the Resend key and an email address of yours
./host.sh account    # creates the relay's Documenso login (once), then closes sign-up
```
Everything secret lands in `apps/relay/docker/.host/` (never committed). **Back up that folder** (password manager or an
encrypted USB stick): it holds the database password, the relay secret and the signing certificate.

## 3. The tunnel
1. Cloudflare dashboard → **Zero Trust → Networks → Tunnels → Create a tunnel → Cloudflared**, name it `capfolder-signing`.
2. On "Install and run a connector", pick **Docker** and copy the long token after `--token` (starts with `eyJ`).
   Paste it in `.host/host.env` as `TUNNEL_TOKEN=eyJ...`. Don't run Cloudflare's command; `host.sh` runs the connector.
3. **Public hostnames** (Next, or the tunnel's *Public Hostname* tab), add two:
   - Subdomain `relay`, your domain, Service **HTTP**, URL `relay:8787`
   - Subdomain `sign`, your domain, Service **HTTP**, URL `documenso:3000`

## 4. Start it
```
./host.sh up
```
Check `https://relay.capfolder.com/health` in a browser: `{"ok":true,"service":"capfolder-relay"}`.
Then in the app: Settings → Signing → verify your email, and send yourself a test document.

## Keep it running (laptop)
- Plugged in: System Settings → Battery → Options → **Prevent automatic sleeping on power adapter when the display is off**.
  Or run `caffeinate -s` in a terminal window while you're away.
- Closed lid or sleep = signing is offline. Envelopes wait; links work again when the laptop is back.
- Containers restart by themselves after a reboot once Docker Desktop starts.

## Day to day
| | |
|---|---|
| `./host.sh status` | what's running |
| `./host.sh logs` | live logs (Ctrl+C to stop watching) |
| `./host.sh pause` / `resume` | kill switch: refuse new envelopes (status, downloads and reminders keep working) |
| `./host.sh down` | stop everything (data is kept) |

Fair use (in `.host/host.env`, then `./host.sh up`): `RELAY_PER_EMAIL_MONTH=5` signing requests (envelopes and
wire-instruction emails) per free account per calendar month (UTC), `RELAY_TOTAL_DAY=15` for everyone together (about 5 emails each keeps Resend under 100 a day). Raise both when you move
to a paid email plan.

**Pro accounts (no monthly limit):** edit `.host/plans/plans.json` (made by `./host.sh up`). The account is the
email the founder verified in the app. Saved changes apply at once, no restart:

```json
{"pro": ["founder@example.com", "tester@example.com"]}
```

A missing or broken file means everyone is free (the relay logs it once). Billing will write this same list later.

Optional, free: Cloudflare → Security → WAF → **Rate limiting rules**: for `relay.<domain>`, 60 requests per minute per IP.

## Moving to a server later
Install Docker on the server, copy the repo and the `.host/` folder, then
`docker exec capfolder-signing-database-1 pg_dump -U documenso documenso > backup.sql` on the laptop,
restore it on the server, and `./host.sh up` there. Stop the laptop (`./host.sh down`) first: the same tunnel token
moves the addresses with it. No DNS changes.

## Known limits
- The signing certificate is self-signed: PDF readers say "signer unknown" in the signature panel. A document-signing
  certificate from a CA replaces `.host/cert.p12` later.
- One instance only: codes and rate limits live in the relay's memory (a restart clears them).
