# Deployment

This guide goes from an empty GitHub repository to a running production site
with its first admin account. It matches `.github/workflows/deploy.yml`,
`config/deploy.yml`, `.kamal/secrets` and the scripts in `script/github/`.

## How a deploy works

1. A PR is merged into `main` (see [Repository protection](#2-protect-main)).
2. The **Deploy** workflow runs the whole CI workflow (`ci.yml`) first.
3. If every CI job passes **and** the repository variable `DEPLOY_ENABLED` is
   `true`, the `deploy` job starts in the `production` environment. Forks and
   fresh clones skip it, so they never try to deploy.
4. The job checks that every required variable and secret is set, builds the
   image natively on GitHub's arm64 runner, and pushes it to GHCR as
   `ghcr.io/<owner>/icon-tracker:<commit sha>` and `:latest`.
5. It loads the SSH deploy key, checks the server's host key, and runs
   `bin/kamal deploy --skip-push --version <commit sha>`. Kamal pulls the
   image on the server, makes sure kamal-proxy is running, starts the new
   container and switches traffic once `/up` answers.
6. On start the container runs `bin/rails db:prepare`
   (`bin/docker-entrypoint`), which creates or migrates the four SQLite
   databases. Solid Queue runs inside Puma.

Only one deploy runs at a time (`concurrency: deploy-production`).

Production reads everything from environment variables. There is no
`config/master.key` and no `credentials.yml.enc`.

## What you need

- An arm64 Linux server you can SSH into. It needs Docker. If it already runs
  other Kamal apps, it already has Docker and kamal-proxy and this app will
  share that proxy. For a brand-new server, run `bin/kamal setup` once from
  your own machine (with the environment from
  [Kamal from your machine](#kamal-from-your-machine)) to install Docker and
  start the proxy.
- A domain name for the app (`APP_HOST`), with DNS you control.
- An SMTP provider (a free tier is enough: the app only sends invitation
  emails) and a From address on a domain whose DNS you control.
- Optionally, a Cloudflare Turnstile site for the testimony form.
- The GitHub CLI (`gh`), signed in as a repository admin, and a local
  checkout where `bin/rails` works (to generate secrets).

## 1. Repository settings

In the repository's **Settings**:

- **Actions > General**: allow GitHub Actions to run. Workflow permissions can
  stay read-only; each workflow sets its own permissions.
- **Code security**: `protect-main.sh` (next step) turns on what is needed.
- **Environments**: see [step 3](#3-the-production-environment).

## 2. Protect `main`

```sh
script/github/protect-main.sh             # uses the current repository
script/github/protect-main.sh OWNER/REPO  # or name it
```

The script is safe to re-run. It creates or updates two rulesets on
`refs/heads/main`:

| Ruleset       | Rules | Bypass |
|---------------|-------|--------|
| `main`        | Changes only through PRs; 1 approving review; code owner review (`.github/CODEOWNERS`); stale approvals dismissed on push; all conversations resolved; squash merge only | Repository admin role, **in pull request mode only** |
| `main-checks` | Required status checks `scan_ruby`, `scan_js`, `lint`, `test` from GitHub Actions, strict (branch must be up to date); linear history; no force push; no deletion | **None** |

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

If you rename a CI job in `.github/workflows/ci.yml`, update
`REQUIRED_CHECKS` in the script and run it again.

## 3. The `production` environment

The deploy job runs in an environment named `production`. Create it under
**Settings > Environments > New environment**, then:

- Add yourself under **Required reviewers** if you want to approve each
  deploy. The deploy job then waits for your approval after CI passes.
- Optionally limit **Deployment branches** to `main`.
- Optionally store the secrets below as environment secrets instead of
  repository secrets (add `--env production` to `gh secret set`). They are then
  released only to the approved deploy job.

## 4. Variables and secrets

`script/github/setup-deploy-env.sh` prints every `gh` command with
placeholders (dry run), or prompts for each value and sets it:

```sh
script/github/setup-deploy-env.sh                     # print the commands
script/github/setup-deploy-env.sh --apply OWNER/REPO  # prompt and set
```

With `--apply`, secrets are read without echo and passed to `gh` on stdin, so
they stay out of shell history. Leave a prompt empty to keep the current
value.

### Repository variables (not secret)

| Variable | Required | Value |
|----------|----------|-------|
| `DEPLOY_ENABLED` | yes | `true` turns deploys on. Anything else skips the deploy job. |
| `DEPLOY_HOST` | yes | IP address or hostname that Kamal SSHes into. |
| `DEPLOY_SSH_USER` | no | SSH user on the server. Default `root`. A non-root user must be able to run Docker. |
| `APP_HOST` | yes | The public domain, e.g. `icons.example.org`. kamal-proxy gets a TLS certificate for it; it is also the passkey relying party ID and the host in email links. |
| `MAIL_FROM` | yes | From address, e.g. `Icon Tracker <noreply@example.org>`. |
| `SMTP_ADDRESS` | yes | SMTP server hostname. |
| `SMTP_PORT` | yes | SMTP port, usually `587` (STARTTLS is used when offered). |
| `TURNSTILE_SITE_KEY` | no | Cloudflare Turnstile site key. Leave unset to disable Turnstile. |
| `GEOCODER_USER_AGENT` | no | User-Agent sent to the geocoding services (OpenStreetMap Nominatim, US Census Geocoder). Default: `IconTracker/1.0 (+https://<APP_HOST>)`. Set it to identify a fork differently, e.g. `MyIconSite/1.0 (+https://icons.example.org)`. Never put a personal email here. |
| `GEOCODING_DISABLED` | no | `true` forces automatic geocoding off server-wide, overriding the admin switch. For emergencies prefer the switch at `/admin/settings`, which needs no redeploy. |

The image owner (`KAMAL_REGISTRY_USERNAME`) is not a variable: the workflow
takes the repository owner, lowercased.

### Repository secrets

| Secret | Required | How to get it |
|--------|----------|---------------|
| `SECRET_KEY_BASE` | yes | `bin/rails secret` |
| `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY` | yes | `bin/rails db:encryption:init` prints all three values |
| `ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY` | yes | as above |
| `ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT` | yes | as above |
| `SMTP_USERNAME` | yes | From your mail provider |
| `SMTP_PASSWORD` | yes | From your mail provider (password or API key) |
| `DEPLOY_SSH_KEY` | yes | Private key of the deploy key pair, see [step 5](#5-ssh-deploy-key-and-known_hosts) |
| `DEPLOY_SSH_KNOWN_HOSTS` | yes | `known_hosts` line(s) for `DEPLOY_HOST`, see step 5 |
| `TURNSTILE_SECRET_KEY` | no | From the Cloudflare dashboard. Turnstile is on only when both Turnstile values are set. |
| `KAMAL_REGISTRY_PASSWORD` | no | A classic PAT with `read:packages`, only if the GHCR package stays private, see [step 6](#6-ghcr-image-visibility) |

Generated values can be piped straight in, for example:

```sh
bin/rails secret | gh secret set SECRET_KEY_BASE --repo OWNER/REPO
```

**Keep a copy of the three Active Record encryption values somewhere safe**
(a password manager). They encrypt the TOTP secrets. If they are lost or
changed after data exists, those secrets cannot be decrypted and every
password + TOTP user needs a new invitation. Changing `SECRET_KEY_BASE` signs
everyone out.

## 5. SSH deploy key and known_hosts

Use a dedicated key pair for deploys, not your personal key:

```sh
ssh-keygen -t ed25519 -N '' -C icon-tracker-deploy -f ./icon-tracker-deploy
ssh-copy-id -i ./icon-tracker-deploy.pub <user>@<DEPLOY_HOST>
gh secret set DEPLOY_SSH_KEY --repo OWNER/REPO < ./icon-tracker-deploy
rm ./icon-tracker-deploy
```

The deploy job uses strict host key checking, so it needs the server's host
key in advance:

```sh
ssh-keyscan -t ed25519 <DEPLOY_HOST> > ./known_hosts.deploy
ssh-keygen -lf ./known_hosts.deploy
```

Compare the fingerprint with the one the server reports itself (run
`ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub` on the server). The host in
the `known_hosts` line must be exactly the `DEPLOY_HOST` value (an IP address
if `DEPLOY_HOST` is an IP). Then:

```sh
gh secret set DEPLOY_SSH_KNOWN_HOSTS --repo OWNER/REPO < ./known_hosts.deploy
```

The job tests the connection (`ssh -o BatchMode=yes <user>@<host> true`)
before deploying, so a wrong key or host entry fails early with a clear
error.

## 6. GHCR image visibility

The deploy job pushes the image with its own `GITHUB_TOKEN`, and by default
also gives that token to Kamal so the server can pull during the deploy. That
token expires when the job ends, so the server cannot pull with it later (for
example a `bin/kamal rollback` or `bin/kamal app boot` run from your machine
to an image the server no longer has). Choose one:

- **Make the package public** (simplest for an open-source app): after the
  first deploy has pushed the image, go to your profile or organization,
  **Packages > icon-tracker > Package settings > Change visibility**.
- **Keep it private** and set the `KAMAL_REGISTRY_PASSWORD` secret to a
  classic PAT with `read:packages`. The workflow then uses it instead of
  `GITHUB_TOKEN`, and it stays valid on the server.

The image carries an `org.opencontainers.image.source` label, which links the
package to the repository.

## 7. DNS for `APP_HOST`

Create an `A` record (and `AAAA` if the server has IPv6) for `APP_HOST`
pointing at the server. It must resolve, and ports 80 and 443 must be
reachable, **before the first deploy**, because kamal-proxy obtains the
Let's Encrypt certificate for `APP_HOST` itself. Production forces HTTPS and
sends HSTS.

`APP_HOST` is fixed once users exist: passkeys are bound to it (it is the
WebAuthn relying party ID), so moving to another domain means everyone must
register new passkeys.

## 8. Email DNS (SPF and DKIM)

Invitations are the only email the app sends, but they must arrive. On the
domain of `MAIL_FROM`, add the records your SMTP provider gives you:

- **SPF**: a `TXT` record such as `v=spf1 include:<provider's domain> ~all`.
  If the domain already has an SPF record, add the provider's `include:` to it
  rather than creating a second record.
- **DKIM**: the `TXT` or `CNAME` record(s) for the provider's signing key.
- **DMARC** (recommended): a `TXT` record at `_dmarc.<domain>`, for example
  `v=DMARC1; p=none; rua=mailto:<you>` to start with.

Then send a test invitation (step 10 does this) and check that it arrives and
passes SPF and DKIM.

## 9. First deploy

1. Set `DEPLOY_ENABLED` to `true`.
2. Merge a PR into `main`, or run the **Deploy** workflow by hand
   (**Actions > Deploy > Run workflow**, on `main`).
3. Approve the `production` deployment if you added a required reviewer.
4. Watch the job. When it finishes, `https://APP_HOST/up` should answer, and
   the home page should say that no icons have been published yet.

The database starts empty. `db/seeds.rb` does nothing outside development.

## 10. Create the first admin

There is no sign-up page, no admin bootstrap task and no seed for production:
the only way to create the first account is the Rails console. Every
invitation needs an inviter (`invited_by` is required), so the first admin is
created directly and then invites themselves. Accepting that invitation signs
them in and takes them to passkey setup.

Open a console on the server (see [Kamal aliases](#kamal-from-your-machine)
or [without Kamal](#without-kamal)) and run, with your own name and address:

```ruby
admin = User.create!(email_address: "you@example.org", name: "Your Name", role: "admin")
invitation = Invitation.create!(email_address: admin.email_address, name: admin.name,
                                role: "admin", invited_by: admin)

# Either email the link (this also tests SMTP):
InvitationMailer.with(invitation:, token: invitation.token).invite.deliver_now
# or print it:
puts "https://#{ENV.fetch("APP_HOST")}/invitations/accept?token=#{invitation.token}"
```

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

## Kamal from your machine

The deploy workflow is the normal path, but you can run Kamal yourself, for
example for the console. `config/deploy.yml` needs these in your environment:

```sh
export KAMAL_REGISTRY_USERNAME=<github owner, lowercase>
export DEPLOY_HOST=... APP_HOST=... MAIL_FROM=... SMTP_ADDRESS=... SMTP_PORT=...
export DEPLOY_SSH_USER=...   # if not root
```

You also need SSH access to the server with your own key. Commands that start
containers or log in to the registry (`deploy`, `setup`, `app boot`) also
need the secrets listed in `.kamal/secrets` exported.

The aliases in `config/deploy.yml`:

| Command | What it does |
|---------|--------------|
| `bin/kamal console` | `bin/rails console` in the running container |
| `bin/kamal shell` | `bash` in the running container |
| `bin/kamal logs` | Follow the app logs |
| `bin/kamal dbc` | `bin/rails dbconsole` (the SQLite shell) in the running container |

Other useful commands: `bin/kamal app details`, `bin/kamal rollback <sha>`
(a previous image still on the server), `bin/kamal app version`.

`bin/kamal deploy` from your own machine builds an arm64 image (emulated with
QEMU on an amd64 machine unless you configure a remote builder) and pushes it
to GHCR, so it needs `KAMAL_REGISTRY_PASSWORD` with `write:packages`.

### Without Kamal

On the server:

```sh
docker ps --filter label=service=icon-tracker --filter label=role=web
docker exec -it <container id> bin/rails console
```

## Backups

All persistent data lives in the Docker volume **`icon_tracker_storage`**,
mounted at `/rails/storage`:

- `production.sqlite3`: the main database (users, icons, parishes, visits,
  testimonies, invitations, audit trail). This is what matters most.
- `production_queue.sqlite3`, `production_cache.sqlite3`,
  `production_cable.sqlite3`: jobs, cache and cable. Losing these loses
  pending emails and rate-limit counters, nothing more.
- Active Storage files (icon images), in subdirectories of the same volume.

The Active Record encryption keys and `SECRET_KEY_BASE` are **not** in the
volume. Keep them in a password manager as well as in GitHub secrets.

Back the volume up off the server. These are recommendations; nothing is
configured in this repository:

- **The server's existing backups**, if they cover Docker volumes. Do not
  copy a live SQLite file directly, as the copy can be inconsistent. Take a
  consistent snapshot first and back up the snapshot. The image includes the
  `sqlite3` CLI:

  ```sh
  docker exec <container id> sqlite3 /rails/storage/production.sqlite3 \
    ".backup '/rails/storage/production-backup.sqlite3'"
  docker volume inspect icon_tracker_storage --format '{{ .Mountpoint }}'
  ```

  Run it from cron before the server's backup, and copy the snapshot plus the
  Active Storage directories.
- **Litestream**, for continuous replication of `production.sqlite3` to
  S3-compatible storage. It would run as a Kamal accessory or sidecar sharing
  the volume. It is not set up here.

Test a restore at least once.

## Day to day

- Every merged PR deploys automatically (after approval, if the `production`
  environment requires it).
- Dependabot opens grouped PRs every Monday. They go through the same CI and
  review as any other PR.
- The Ruby base image is not updated by Dependabot. Bump `.ruby-version` and
  `ARG RUBY_VERSION` in the `Dockerfile` together.
- The page footer links to the source code via `SOURCE_CODE_URL`. The deploy
  workflow sets it to `https://github.com/<owner>/<repo>` of the repository
  being deployed; set the optional `SOURCE_CODE_URL` repository variable to
  override it. If you run a modified copy, the AGPL requires you to offer its
  source to your users, so keep that link pointing at your modified code.
- Parish addresses are geocoded in the background with OpenStreetMap
  Nominatim, plus the US Census Geocoder for US addresses. Both are free and
  need no API key. Geocoding is on whenever `APP_HOST` is set. Follow the
  [Nominatim usage policy](https://operations.osmfoundation.org/policies/nominatim/).
  The app already sends an identifying User-Agent, makes at most one request
  per second and caches results. Don't bulk-geocode many parishes from the
  console. The public map must credit "© OpenStreetMap contributors". Failed
  lookups show in `/manage/parishes`, where editors can type coordinates.
