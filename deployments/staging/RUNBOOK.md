# Staging runbook — AB LEARNING

Staging is the last step before production. It runs the same images as
production would, with **sandbox payments only**, no demo accounts, and its
own database. Production stays disabled until the owner approves it in
writing.

## 1. Layout

```
internet ──https──> host TLS proxy (Caddy / nginx / LB)
                        │  127.0.0.1:${WEB_HOST_PORT}
                        ▼
                  web  (nginx: Flutter build, /api and /uploads proxied)
                        │  docker network 172.28.0.0/24
                        ▼
                  api  (Go, APP_ENV=staging, migrations at start-up)
                        │
                        ▼
                  mysql (no published port; volume mysql_data)
```

* `docker-compose.yml` — the stack. `staging.sh` — every operation below.
* `env.staging.example` — template. The real `.env.staging` lives only on the
  server (`chmod 600`, git-ignored). Secrets: `openssl rand -hex 32`.
* The API refuses to start in staging with demo seed data, `AUTH_DELIVERY=log`,
  a short JWT/webhook secret, `CORS_ALLOW_ORIGIN=*` or live payments.

## 2. First-time server setup (needs approval: infrastructure change)

1. Linux host with Docker Engine + Compose v2, 4 GB RAM, 40 GB disk.
2. DNS `staging.<domain>` → host; TLS proxy forwarding to
   `127.0.0.1:8088`, setting `X-Forwarded-For` and `X-Forwarded-Proto`.
   Example (Caddy): `staging.example.com { reverse_proxy 127.0.0.1:8088 }`.
3. Firewall: only 22 and 443 (and 80 for certificate issuance) open.
4. `git clone` the repository, `cd deployments/staging`,
   `cp env.staging.example .env.staging && chmod 600 .env.staging`, fill in.
5. `./staging.sh preflight` until it passes.
6. Optional: expose the Mailpit inbox to testers, e.g. Caddy
   `mail-staging.example.com { reverse_proxy 127.0.0.1:8025 }` (it keeps
   its own login), or use `ssh -L 8025:127.0.0.1:8025 <host>`.

## 3. Release

1. CI on the commit is green (all jobs, including **Staging config**).
2. Announce the window; staging data is test data but keep it intact.
3. On the server: `git fetch && git checkout <commit or tag>`.
4. `./staging.sh deploy` — runs preflight, backs up the database and
   uploads into `backups/`, keeps the running images as `:rollback`,
   builds, starts with `--wait`, then runs `verify`.
5. Acceptance checks by hand (section 5). Record the commit and result.

## 4. Rollback

**Application** (always safe, no data change):

```
./staging.sh rollback        # re-tags :rollback images and restarts
```

**Database** (only when the failed release ran a migration the previous
version cannot use — migrations are forward-only). This replaces data, so
it needs the owner's approval first:

1. `./staging.sh rollback` (application first).
2. Find the backup taken by the failed deploy: `ls -t backups/`.
3. Verify it: `cd backups && sha256sum -c SHA256SUMS-<time>`.
4. Rehearse into a separate database (default, nothing overwritten):
   `cd ../../ab-learning-api && ENV_FILE=../deployments/staging/.env.staging
   COMPOSE_FILE=../deployments/staging/docker-compose.yml
   scripts/db-restore.sh ../deployments/staging/backups/ab_learning-<time>.sql.gz`
5. With approval, restore over the live database: same command plus
   `--overwrite` (it asks you to type the database name).
6. `./staging.sh verify`.

## 5. Acceptance checklist (by hand, after each release)

- [ ] Register a new learner; the code arrives in Mailpit and verifies.
- [ ] Forgot password: the Mailpit link opens the app's reset page; the
      new password works; the link does not work a second time.
- [ ] Log in, log out, log in again.
- [ ] Buy a paid course with the sandbox gateway; order shows paid; course
      opens; progress saves; quiz completes the lesson.
- [ ] Instructor: create a course with a lesson, upload an image; it is
      visible after publishing.
- [ ] Admin: change a setting → shows in Audit Log; refund the test order
      (sandbox) → order refunded.
- [ ] Employer: add employee, assign a learning path within budget.
- [ ] Mobile width (375 px) and desktop width render without overflow.
- [ ] Browser console has no CSP or network errors.

## 6. Known limits of staging today

* E-mail (sign-up codes, password-reset links) goes to **Mailpit**, never to
  real inboxes. Testers open the inbox at `127.0.0.1:${MAILPIT_HOST_PORT}`
  (SSH tunnel, or a second TLS proxy site with its own hostname); it asks
  for `MAILPIT_UI_USER` / `MAILPIT_UI_PASSWORD`. Production needs a real
  provider over TLS — the API refuses plain SMTP there.
* Payments are sandbox (or Stripe test mode); no money moves.
* Backups are local to the server. Copy `backups/` off the host (encrypted)
  on a schedule before relying on staging data.

## 7. Production

Not enabled. Before it: completed staging acceptance, owner approval,
production secrets in a secret store, off-host encrypted backups with a
tested restore, monitoring/alerting on `/healthz` and `/api/v1/health`,
and a separate approval for any live payment mode.
