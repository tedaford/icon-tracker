# Deployment

This guide goes from a fresh clone to a running production site with its
first admin account, on a server that may already run other Kamal apps. It
matches `.github/workflows/publish-image.yml`, `config/deploy.yml`,
`.kamal/secrets`, `config/deploy.env.example`, `bin/deploy` and `bin/backup`.

## How a release works

1. A PR is merged into `main` (see [Protect `main`](#protect-main)).
2. The **Publish image** workflow runs the whole CI workflow (`ci.yml`) first.
3. If every CI job passes, it builds the image natively on GitHub's arm64
   runner and pushes it to the GitHub Container Registry (GHCR) as
   `ghcr.io/<owner>/icon-tracker:<commit sha>` and `:latest`, using only the
   job's own `GITHUB_TOKEN`.
4. **You deploy it from your own machine** with `bin/deploy`. It loads your
   private deploy settings, takes the commit at `origin/main` and runs
   `bin/kamal deploy --skip-push --version <sha>`. Kamal SSHes into the
   server, logs in to GHCR there, pulls that image, makes sure kamal-proxy is
   running, starts the new container and switches traffic once `/up`
   answers.
5. On start the container runs `bin/rails db:prepare`
   (`bin/docker-entrypoint`), which creates or migrates the four SQLite
   databases. Solid Queue runs inside Puma.

Merging to `main` publishes a release candidate; nothing reaches production
until you run `bin/deploy`.

Production reads everything from environment variables. There is no
`config/master.key` and no `credentials.yml.enc`.

### `--skip-push` needs no Docker on your machine

In Kamal 2.12, `kamal deploy --skip-push` replaces the "build and push" step
with `kamal build pull` only. That step logs in to the registry **on the
server** (`docker login` over SSH) and pulls the image there; it does not
check for Docker locally, does not log in to the registry locally and does
not build anything. Before starting the image, Kamal checks that it carries
the label `service=icon-tracker`, which the publish workflow adds.

## Why GitHub has no access to the server

GitHub builds and publishes the image and nothing else. It holds no SSH key,
no server address and no app secrets, and it cannot deploy.

The production server is shared: it also runs a church website and other
apps. A deploy key for Kamal is effectively root on that server (Kamal needs
to run Docker). If such a key lived in GitHub, then a compromised
third-party action, a malicious dependency update that reaches a workflow, or
a mistake in a workflow could use it to reach every app and every database
on the server, not just this one. Keeping deploys on the owner's machine
means the worst a compromised pipeline can do is publish a bad image, which
nobody runs until the owner deploys it.

The cost is that deploys are a manual step. They take one command.

## What you need

- An arm64 Linux server you can SSH into as a user that can run Docker
  (`root` by default). If it already runs other Kamal apps, it already has
  Docker and kamal-proxy and this app will share that proxy.
- On your machine: Ruby (see `.ruby-version`) with `bundle install` done, git,
  ssh, and `sqlite3` (for backups). **No Docker needed.**
- A domain name for the app (`APP_HOST`), with DNS you control.
- An SMTP provider (a free tier is enough: the app only sends invitation
  emails) and a From address on a domain you can verify with it.
- A GitHub personal access token (classic) with **only** the
  `read:packages` scope, for pulling the image.
- Optionally, a Cloudflare Turnstile site for the testimony form.

### Shared servers: keep Kamal versions in step

All Kamal apps on a server share one kamal-proxy container. Use the same
Kamal version (`Gemfile.lock`) in every app that deploys to it. If one app
upgrades Kamal and the new version needs a newer proxy
(`kamal proxy reboot`), that restarts the proxy for every app; plan it for
all of them together.

## Deploy settings (`deploy.env`)

`bin/deploy` and `bin/backup` read your settings and secrets from
`~/.config/icon-tracker/deploy.env` (or the path in `ICON_TRACKER_DEPLOY_ENV`).
This file never goes into the repository, the image or GitHub.

```sh
install -d -m 700 ~/.config/icon-tracker
install -m 600 config/deploy.env.example ~/.config/icon-tracker/deploy.env
$EDITOR ~/.config/icon-tracker/deploy.env
```

`bin/deploy` refuses to run if the file is missing, belongs to someone else,
or is readable by group or others (it must be `chmod 600`). It lists every
missing required setting at once, without printing any values.

The file is sourced by bash: `KEY=value`, no spaces around `=`, and quote
values with spaces (`MAIL_FROM="Icon Tracker <noreply@example.org>"`).

**Keep a copy of the secrets in a password manager too**, above all the three
Active Record encryption values. They encrypt the TOTP secrets. They are not
in the server's backups. If they are lost or changed after data exists,
those secrets cannot be decrypted and every password + TOTP user needs a new
invitation. Changing `SECRET_KEY_BASE` signs everyone out.

### Required

| Setting | Value |
|---------|-------|
| `DEPLOY_HOST` | IP address or hostname that Kamal SSHes into. |
| `APP_HOST` | The public domain, e.g. `icons.example.org`. kamal-proxy gets a TLS certificate for it; it is also the passkey relying party ID and the host in email links. |
| `KAMAL_REGISTRY_USERNAME` | GitHub account or organization that owns the image (`ghcr.io/<this, lowercased>/icon-tracker`). |
| `KAMAL_REGISTRY_PASSWORD` | Classic PAT with only `read:packages`. See [Publishing images](#publishing-images). |
| `SECRET_KEY_BASE` | `bin/rails secret` |
| `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY` | `bin/rails db:encryption:init` prints all three values |
| `ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY` | as above |
| `ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT` | as above |
| `MAIL_FROM` | From address, e.g. `"Icon Tracker <noreply@example.org>"`. |
| `SMTP_ADDRESS` | SMTP server hostname. |
| `SMTP_PORT` | SMTP port, usually `587` (STARTTLS is used when offered). |
| `SMTP_USERNAME` | From your mail provider. |
| `SMTP_PASSWORD` | From your mail provider (password or API key). |

With Resend, for example: `SMTP_ADDRESS=smtp.resend.com`, `SMTP_PORT=587`,
`SMTP_USERNAME=resend`, and `SMTP_PASSWORD` set to a Resend API key.

### Optional

| Setting | Value |
|---------|-------|
| `DEPLOY_SSH_USER` | SSH user on the server. Default `root`. A non-root user must be able to run Docker. |
| `APP_HOST_ALIASES` | Extra hostnames, comma-separated, e.g. `www.icons.example.org`. kamal-proxy gets certificates for them too, and the app redirects them to `APP_HOST`. Each needs a DNS record. |
| `SITE_NAME` | Display name of the site. Default `Icon Tracker`. |
| `SITE_NAME_RU` | Its name when the interface is in Russian. Default: `SITE_NAME`. Passkey and authenticator app labels always use `SITE_NAME`. |
| `TIME_ZONE` | The site's time zone: a Rails time zone name (`bin/rails time:zones`) or IANA name, e.g. `"Eastern Time (US & Canada)"`. Default UTC. Choose the zone where most host parishes are: priests type "publish details at" times in it, and visit times are shown in it. |
| `CONTAINER_MEMORY` | Memory limit of the app container. Default `768m`. See [Resources on a shared server](#resources-on-a-shared-server). |
| `SOURCE_CODE_URL` | The footer's "Source code" link. Default: `bin/deploy` uses the GitHub URL of your checkout's `origin` remote. If you run a modified copy, the AGPL requires you to offer its source to your users, so keep this pointing at your modified code. |
| `TURNSTILE_SITE_KEY`, `TURNSTILE_SECRET_KEY` | Cloudflare Turnstile. It is on only when both are set. |
| `GEOCODER_USER_AGENT` | User-Agent sent to the geocoding services (OpenStreetMap Nominatim, US Census Geocoder). Default: `IconTracker/1.0 (+https://<APP_HOST>)`. Never put a personal email here. |
| `GEOCODING_DISABLED` | `true` forces automatic geocoding off server-wide, overriding the admin switch. For emergencies prefer the switch at `/admin/settings`, which needs no redeploy. |
| `ICON_TRACKER_BACKUP_DIR`, `KEEP` | Where `bin/backup` writes (default `~/icon-tracker-backups`) and how many backups it keeps (default 14). |

To add a new setting to the app: read it from `ENV`, add it to
`config/deploy.yml` (and `.kamal/secrets` if it is secret),
`config/deploy.env.example`, this table, and the required list in
`bin/deploy` if it is required.

## Protect `main`

```sh
script/github/protect-main.sh             # uses the current repository
script/github/protect-main.sh OWNER/REPO  # or name it
```

The script is safe to re-run. It creates or updates two rulesets on
`refs/heads/main`:

| Ruleset       | Rules | Bypass |
|---------------|-------|--------|
| `main`        | Changes only through PRs; 1 approving review; code owner review (`.github/CODEOWNERS`); stale approvals dismissed on push; all conversations resolved; squash merge only | Repository admin role, **in pull request mode only** |
| `main-checks` | Required status checks `scan_ruby`, `scan_js`, `lint`, `test`, `system_test`, `docker_build` from GitHub Actions, strict (branch must be up to date); linear history; no force push; no deletion | **None** |

Why the bypass exists, and why it is split this way: GitHub does not let you
approve your own PR, so the owner could never merge their own changes if the
review rule had no bypass. The bypass is limited to pull request mode, so even
an admin cannot push to `main` directly; the only way to use it is the
"bypass rules" merge on a PR. The required checks live in a separate ruleset
with no bypass at all, so **every merge, including the owner's, needs green
CI**, and only the review requirement can be skipped, and only through a PR.

The script also sets: squash merge only, delete branches after merge, the
"update branch" button, Dependabot vulnerability alerts and security updates,
secret scanning with push protection, and private vulnerability reporting.

The `docker_build` job builds the production image and boots it with
throwaway settings, checking `/up` and the home page, so a broken image can't
be merged. If you rename a CI job, update `REQUIRED_CHECKS` in
`script/github/protect-main.sh` and run the script again.

In **Settings > Actions > General**, allow GitHub Actions to run. Workflow
permissions can stay read-only; each workflow sets its own. The repository
needs no Actions secrets or variables.

## Publishing images

Every push to `main` (and a manual run of **Actions > Publish image > Run
workflow** on `main`) publishes `ghcr.io/<owner>/icon-tracker:<sha>` and
`:latest`. Runs are queued, never run in parallel, so an older commit cannot
overwrite `:latest` after a newer one. The image carries the labels
`service=icon-tracker`, `org.opencontainers.image.source` (which links the
package to the repository), `org.opencontainers.image.revision` and
`org.opencontainers.image.licenses=AGPL-3.0-or-later`.

**The server needs a token to pull, whatever the package's visibility.** Kamal
always runs `docker login ghcr.io` on the server with
`KAMAL_REGISTRY_USERNAME` and `KAMAL_REGISTRY_PASSWORD`, and Docker saves
that login in the server's Docker config. So:

- Create a classic PAT at **GitHub > Settings > Developer settings >
  Personal access tokens (classic)** with **only** `read:packages`, and put
  it in `deploy.env` as `KAMAL_REGISTRY_PASSWORD`. Never give the server a
  token that can write.
- After the first publish, choose the package's visibility under your
  profile's **Packages > icon-tracker > Package settings**. **Public** suits
  an open-source app (anyone can pull the same code that is on GitHub).
  **Private** works too; the PAT above can read it.

Deploy only after the workflow for that commit is green. If `bin/deploy` stops
at the pull with "manifest unknown", the image for that commit is not
published yet. Kamal fails there before touching the running app.

## DNS

Create `A` records (and `AAAA` if the server has IPv6) for `APP_HOST` and
for every name in `APP_HOST_ALIASES` (for example the apex and `www`),
pointing at the server. Ports 80 and 443 must be reachable.

kamal-proxy gets the Let's Encrypt certificates itself, for each host, when it
is first asked for them, so the names must already point at the server when
the site goes live. Set the records shortly before the first deploy (a low
TTL helps if you move them later). Production forces HTTPS and sends HSTS.

`APP_HOST` is fixed once users exist: passkeys are bound to it (it is the
WebAuthn relying party ID), so moving to another domain means everyone must
register new passkeys. Aliases can change freely.

## Email

Invitations are the only email the app sends, but they must arrive.

1. Add and verify the `MAIL_FROM` domain with your SMTP provider (with
   Resend: **Domains > Add domain**).
2. Add the DNS records the provider gives you on that domain:
   - **SPF**: a `TXT` record such as `v=spf1 include:<provider's domain> ~all`
     (some providers put it on a subdomain used as the bounce address). If
     the domain already has an SPF record, add the provider's `include:` to it
     rather than creating a second record.
   - **DKIM**: the `TXT` or `CNAME` record(s) for the provider's signing key.
   - **DMARC** (recommended): a `TXT` record at `_dmarc.<domain>`, for example
     `v=DMARC1; p=none; rua=mailto:<you>` to start with.
3. Wait until the provider shows the domain as verified.

Then send a test invitation ([Create the first admin](#create-the-first-admin)
does this) and check that it arrives and passes SPF and DKIM.

## First deploy

On a server that already runs kamal-proxy for other apps, the first deploy is
the same as every other:

```sh
bin/deploy
```

Use `bin/deploy`, not `bin/deploy setup`. In Kamal 2.12, `kamal setup` is
`kamal server bootstrap` (install Docker if it is missing) followed by the
same deploy; `kamal deploy` already creates the `kamal` Docker network if
needed and starts kamal-proxy only if it is not running (`docker start` of the
existing proxy, which is already running here). Neither restarts the shared
proxy. Only a brand-new server without Docker needs `bin/deploy setup
--skip-push --version <sha>` once.

When it finishes:

1. `https://APP_HOST/up` should answer, and the home page should say that no
   icons have been published yet.
2. Run the smoke check (see [After every deploy](#after-every-deploy)).

The database starts empty. `db/seeds.rb` does nothing outside development.

## Create the first admin

There is no sign-up page, no admin bootstrap task and no seed for production:
the only way to create the first account is the Rails console. Every
invitation needs an inviter (`invited_by` is required), so the first admin is
created directly and then invites themselves. Accepting that invitation signs
them in and takes them to passkey setup.

Open a console on the server with `bin/deploy console` (or
[without Kamal](#without-kamal)) and run, with your own name and address and
your language (`locale: "en"` for English, `"ru"` for Russian):

```ruby
admin = User.create!(email_address: "you@example.org", name: "Your Name", role: "admin")
invitation = Invitation.create!(email_address: admin.email_address, name: admin.name,
                                role: "admin", invited_by: admin, locale: "ru")

# Either email the link (this also tests SMTP):
InvitationMailer.with(invitation:, token: invitation.token).invite.deliver_now
# or print it:
puts "https://#{ENV.fetch("APP_HOST")}/invitations/accept?locale=#{invitation.locale}&token=#{invitation.token}"
```

The email is written in the invitation's language, and the link (emailed or
printed) opens the site in it.

Then:

1. Open the link on `https://APP_HOST` within 7 days and accept.
2. Register a passkey. As an admin without an exception you must use a
   passkey; the account cannot do anything else until it has one.
3. Invite a second admin from `/invitations`. Admins cannot change their own
   account, and only an admin can re-invite an admin, so a second admin is
   your recovery path if you lose your passkeys.

The raw token exists only in that console session (the database stores its
digest). If you lose the link, create another invitation the same way. The
account changes made in the console have no acting user, so the audit trail
shows them as "System".

## After every deploy

Run the smoke check against production:

```sh
script/smoke-check https://<APP_HOST> <icon-slug> --production
```

See [smoke-check.md](smoke-check.md) for what it checks.

## Everyday commands

`bin/deploy` with arguments runs any Kamal command with your settings loaded:

| Command | What it does |
|---------|--------------|
| `bin/deploy` | Deploy the image for `origin/main` |
| `bin/deploy console` | `bin/rails console` in the running container |
| `bin/deploy shell` | `bash` in the running container |
| `bin/deploy logs` | Follow the app logs |
| `bin/deploy dbc` | `bin/rails dbconsole` (the SQLite shell) in the running container |
| `bin/deploy app details` | Container status |
| `bin/deploy app version` | The version (commit sha) that is running |
| `bin/deploy rollback <sha>` | See [Rollback](#rollback) |

`bin/deploy` warns if your checkout is not at `origin/main`: Kamal reads
`config/deploy.yml` and `.kamal/secrets` from your checkout, so deploy from an
up-to-date `main`. To deploy a specific published commit:
`bin/deploy deploy --skip-push --version <sha>`.

Don't run plain `bin/kamal deploy`: without `--skip-push` it would try to
build the image locally.

### Without Kamal

On the server:

```sh
docker ps --filter label=service=icon-tracker --filter label=role=web
docker exec -it <container id> bin/rails console
```

## Rollback

Kamal keeps the last few stopped containers on the server. To switch back to
one of them (no pull needed):

```sh
bin/deploy app containers          # list the versions still on the server
bin/deploy rollback <sha>
```

If that version's container is gone, deploy its image again from GHCR:
`bin/deploy deploy --skip-push --version <sha>`.

A rollback does not undo database migrations. Migrations that only add
tables or columns are harmless to an older version; for anything else, check
the migration before rolling back, or restore a backup.

## Backups

All persistent data lives in the Docker volume **`icon_tracker_storage`**,
mounted at `/rails/storage`:

- `production.sqlite3`: the main database (users, icons, parishes, visits,
  testimonies, invitations, audit trail). This is what matters.
- `production_queue.sqlite3`, `production_cache.sqlite3`,
  `production_cable.sqlite3`: jobs, cache and cable. They are disposable:
  losing them loses pending emails and rate-limit counters, nothing more, and
  the app recreates them empty.
- Active Storage files (icon images), in subdirectories of the same volume.

The Active Record encryption keys and `SECRET_KEY_BASE` are **not** in the
volume. They are in your `deploy.env`; keep them in a password manager too.

### Taking a backup

```sh
bin/backup              # take one
bin/backup --dry-run    # show the commands it would run
```

Over SSH, `bin/backup` finds the running container, takes a consistent
snapshot of `production.sqlite3` inside it with `sqlite3 .backup` (safe while
the app is writing; never copy the live file), streams it to your machine,
deletes the snapshot from the server, and streams a `tar.gz` of the Active
Storage files. It then checks the copy (`PRAGMA integrity_check` must say
`ok`, and `gzip -t`), and keeps the newest `KEEP` backups (default 14). A
failed run keeps nothing. Each backup is a folder
`~/icon-tracker-backups/<UTC timestamp>/` with `production.sqlite3`,
`storage.tar.gz` and `image.txt` (the image that was running). Backups
contain personal data and are written readable only by you.

Run it daily, for example from cron on a machine that is usually on:

```cron
17 3 * * * cd /path/to/icon-tracker && bin/backup >> ~/icon-tracker-backups/backup.log 2>&1
```

This needs SSH to the server without a passphrase prompt (an agent, or a key
kept for this purpose). Copy the backup folder somewhere else as well (another
disk or an encrypted cloud backup).

### Restoring

Test this at least once, ideally on a scratch server.

1. Note the running version and stop the app (the site is down until step 4):

   ```sh
   bin/deploy app version
   bin/deploy app stop
   ```

2. Copy the backup to the server:

   ```sh
   scp -r ~/icon-tracker-backups/<timestamp> <user>@<DEPLOY_HOST>:/root/icon-tracker-restore
   ```

3. On the server, put the files into the volume. This uses the app image
   itself, as root, so no other image is needed:

   ```sh
   image=$(cat /root/icon-tracker-restore/image.txt)
   docker run --rm --user 0 --entrypoint bash \
     -v icon_tracker_storage:/rails/storage \
     -v /root/icon-tracker-restore:/restore:ro \
     "$image" -c 'cd /rails/storage &&
       rm -f production.sqlite3-wal production.sqlite3-shm &&
       cp /restore/production.sqlite3 production.sqlite3 &&
       tar -xzf /restore/storage.tar.gz &&
       chown -R 1000:1000 /rails/storage'
   rm -rf /root/icon-tracker-restore
   ```

4. Start the app again, with the version from step 1:

   ```sh
   bin/deploy app start --version <sha>
   ```

   On boot, `db:prepare` migrates the restored database if it is older than
   the code.

5. Sign in and check recent data, then run the smoke check.

The restored data must be used with the same Active Record encryption keys as
when it was backed up.

## Resources on a shared server

The app shares the server with other apps, so it is kept small:

- One Puma process with 3 threads (`RAILS_MAX_THREADS: 3` in
  `config/deploy.yml`); Solid Queue runs inside it. Do not set
  `WEB_CONCURRENCY`: each extra worker is a full copy of the app in memory.
- The container is limited to `CONTAINER_MEMORY` (default `768m`, through
  Kamal's `servers.web.options.memory`). If it goes over, Docker kills it and
  restarts it, rather than letting it push the other apps into swap. CI boots
  the image under the same limit. Raise the limit if `docker stats` shows the
  container near it in normal use.
- jemalloc is enabled in the image to keep Ruby's memory use down.
- Container logs are capped at 100 MB (`logging` in `config/deploy.yml`).

Check usage on the server with `docker stats --no-stream`.

## Uptime monitoring

Point a free uptime monitor (for example UptimeRobot or Better Stack) at
`https://APP_HOST/up` every few minutes, alerting you by email. `/up`
answers 200 when the app has booted, and is not logged.

## Day to day

- Merging a PR publishes an image; run `bin/deploy` when you want it live,
  then the smoke check.
- Dependabot opens grouped PRs every Monday. They go through the same CI and
  review as any other PR.
- The Ruby base image is not updated by Dependabot. Bump `.ruby-version` and
  `ARG RUBY_VERSION` in the `Dockerfile` together.
- Parish addresses are geocoded in the background with OpenStreetMap
  Nominatim, plus the US Census Geocoder for US addresses. Both are free and
  need no API key. Geocoding is on whenever `APP_HOST` is set. Follow the
  [Nominatim usage policy](https://operations.osmfoundation.org/policies/nominatim/).
  The app already sends an identifying User-Agent, makes at most one request
  per second and caches results. Don't bulk-geocode many parishes from the
  console. The public map must credit "© OpenStreetMap contributors". Failed
  lookups show in `/manage/parishes`, where editors can type coordinates.
