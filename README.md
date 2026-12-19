# Icon Tracker

Icon Tracker publishes the visit schedules of traveling wonderworking Orthodox
icons. It starts with the Pokrov icon of the Theotokos; the Iveron and Kursk
Root icons are likely next.

When an icon travels, the faithful want to know where it will be, and parishes
want to show the schedule on their own websites. The people who actually hold
that information, the icon's guardians and the parish priests who host it,
keep the schedule up to date here themselves. The public can read the upcoming
and past visits and approved testimonies, and parishes can embed a read-only
view on their own sites.

The project is free software under the AGPL-3.0-or-later and is built to cost
almost nothing to run: one small Rails app on SQLite, deployed with Kamal to a
server that already hosts other apps.

## Features

- **Public pages.** A list of published icons, and a page per icon with its
  upcoming and past visits, its history, feast days, a public contact, and
  approved testimonies.
- **Visit privacy.** Each visit can hold back its details until a chosen time
  (`details_public_at`). Until then the public sees only the dates, the status
  and the city, region and country: no parish name, address, schedule or notes.
  Cancelled visits are never shown publicly. There is no live location
  tracking of any kind.
- **Embedding.** Any website can show an icon's upcoming visits in a plain
  `<iframe>`. An optional script lets the frame grow to fit its content.
- **JSON.** `/icons.json` and `/icons/<slug>.json` expose the same public data,
  readable cross-origin.
- **Testimonies.** A public form with a consent box, rate limiting, a honeypot
  and optional Cloudflare Turnstile. Every testimony is moderated before it is
  shown, and the submitter's contact details are never published.
- **Management area (`/manage`).** Guardians and priests edit visits within
  their own scope; admins manage everything. Every change is recorded with the
  person who made it.
- **Invite-only accounts.** No public sign-up and no self-service password
  reset. Admins invite anyone; guardians invite priests for a parish. A lost
  device is recovered with a fresh invitation.
- **Passkeys first.** Admins and guardians must sign in with a passkey unless
  an admin grants them a recorded exception. Priests, and privileged users
  with an exception, may use a password together with an authenticator app
  (TOTP). A password alone never signs anyone in.

## Embedding the schedule

Every published icon page has an **Embed this** section with ready-made code
for that icon. Copy it from there; it already contains the right URL and,
for the optional script, the right integrity hash.

The recommended embed is a plain sandboxed iframe. It needs no script on your
page:

```html
<iframe src="https://ICON-TRACKER-HOST/embed/icons/pokrov"
  title="Upcoming visits: Pokrov Icon of the Theotokos"
  width="100%" height="480" loading="lazy"
  style="border:0;max-width:100%"
  referrerpolicy="strict-origin-when-cross-origin"
  sandbox="allow-scripts allow-popups allow-popups-to-escape-sandbox"></iframe>
```

If you want the frame to grow to fit its content, use the auto-height variant
instead. It adds `data-icon-tracker` and `allow-same-origin` to the iframe and
loads a small helper script pinned with Subresource Integrity (SRI). Copy the
`integrity` value from the icon page; do not type it by hand.

See [docs/embedding.md](docs/embedding.md) for the auto-height snippet, the
JSON endpoints, and what the embed shows.

## Development

### Prerequisites

- Ruby, at the version in [`.ruby-version`](.ruby-version)
- SQLite
- libvips (for icon image variants)

Development and test need no credentials or secrets.

### Set up and run

```sh
bin/setup                # install gems, prepare the database, start the server
bin/setup --skip-server  # the same without starting the server
bin/dev                  # start the server later
bin/rails db:seed        # load the sample data (development only, idempotent)
```

Then open <http://localhost:3000>.

**Use `http://localhost:3000` exactly.** Passkeys (WebAuthn) are bound to an
origin, and in development the only allowed origin is `http://localhost:3000`
with the relying party ID `localhost`. They do not work on `127.0.0.1`, another
port, or a LAN address.

### Sample data and signing in

`db/seeds.rb` creates placeholder data in development only: three icons (Pokrov
published, Iveron and Kursk Root as drafts), three example parishes, three
Pokrov visits (one past, one upcoming, one with its details held back), one
approved and one pending testimony, and three users:

| Email                  | Role     | Scope                         |
|------------------------|----------|-------------------------------|
| `dev@example.org`      | admin    | everything                    |
| `guardian@example.org` | guardian | steward of the Pokrov icon    |
| `priest@example.org`   | priest   | member of the St. Nicholas example parish |

The seed admin and guardian carry an auth exception, so they are allowed the
password + TOTP fallback. Every seed account has the password
`correct horse battery staple` and the same well-known, development-only TOTP
secret (`DEV_TOTP_SECRET` in `db/seeds.rb`). Sign in with the password, then
get the current code with:

```sh
bin/rails runner 'puts ROTP::TOTP.new("JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP").now'
```

(or add that secret to an authenticator app). A code can be used only once,
so wait for the next 30-second window before signing in again.

To try the real invitation flow, including passkey setup, give yourself a
fresh invitation from the console and accept it:

```sh
bin/rails runner '
  user = User.find_by!(email_address: "dev@example.org")
  inv = Invitation.create!(email_address: user.email_address, name: user.name,
                           role: user.role, invited_by: user, locale: "en")
  puts "http://localhost:3000/invitations/accept?locale=#{inv.locale}&token=#{inv.token}"'
```

Open the printed link, accept, and set up a passkey (on `localhost:3000`) or a
password plus an authenticator app. With `locale: "ru"` instead, the
invitation (its email and the link) is in Russian, so the invitee sees the
site in Russian from the start. Accepting an invitation for an existing
account wipes its old credentials, so this also works as a reset. To try
another role, run the same command with that user's email; the seed admin
(`dev@example.org`) can be the inviter for any of them.

### Running the checks

```sh
bin/ci
```

`bin/ci` runs, in order: setup, RuboCop, bundler-audit, the importmap audit,
Brakeman, the test suite, and a seed check. GitHub CI runs the same checks as
the required jobs `scan_ruby`, `scan_js`, `lint` and `test`, plus the browser
tests (`system_test`) and a production image build (`docker_build`). The individual
commands are listed in [CONTRIBUTING.md](CONTRIBUTING.md#running-checks).

## Architecture in brief

- Rails 8.1 with server-rendered HTML, Turbo and Stimulus through importmap (no
  Node build step), and Propshaft for assets.
- SQLite for everything: the main database plus Solid Queue (jobs), Solid
  Cache (cache and rate limits) and Solid Cable. Solid Queue runs inside Puma.
- Passkeys with the `webauthn` gem, TOTP with `rotp`, the audit trail with
  `paper_trail`. Authorization is a handful of model scopes (`manageable_by`,
  `moderatable_by`) used by every management controller.
- Request areas: the public site, the embed (`/embed/icons/:slug`), JSON, the
  management area (`/manage`), sign-in and account pages, invitations, and user
  administration (`/admin/users`).

Details: [docs/architecture.md](docs/architecture.md). Threat model and
mitigations: [docs/security.md](docs/security.md). For parish priests and
helpers: [docs/guide-for-parishes.md](docs/guide-for-parishes.md). The public
privacy notice is at `/privacy`.

## Deployment

Production runs as a Docker container deployed with Kamal 2 to an arm64 server
behind kamal-proxy, which provides TLS through Let's Encrypt. A push to `main`
runs CI and then builds the image on an arm64 GitHub runner and pushes it to
GHCR. GitHub has no access to the server: the owner deploys the published
image from their own machine with `bin/deploy`, and backs up with
`bin/backup`.
Production reads every setting and secret from the environment. There is no
`config/master.key` and no `credentials.yml.enc`.

The full setup, from deploy settings to the first admin account, is in
[docs/deployment.md](docs/deployment.md). After each deploy, run
[`script/smoke-check`](docs/smoke-check.md) against the live site.

## Contributing and security

- How to contribute, the PR workflow and commit conventions:
  [CONTRIBUTING.md](CONTRIBUTING.md)
- How to report a vulnerability privately: [SECURITY.md](SECURITY.md)
- Guide for AI coding agents working on this repository: [AGENTS.md](AGENTS.md)

## License

Icon Tracker is licensed under the GNU Affero General Public License, version
3 or later (AGPL-3.0-or-later). See [LICENSE](LICENSE).

In short: you may use, study, change and share it. If you run a **modified**
copy as a service that other people use over a network, the AGPL requires you
to offer those users the complete corresponding source code of your modified
version, under the same license. The page footer shows a "Source code" link
when the `SOURCE_CODE_URL` environment variable is set. `bin/deploy` sets it
to the GitHub repository of the checkout you deploy from (override it with
`SOURCE_CODE_URL` in your deploy settings), so a fork deployed from its own
checkout links to its own source. This summary is not legal advice; the
license text is what counts.
