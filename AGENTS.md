# AGENTS.md

Guide for AI coding agents working on this repository. Read it before
changing anything.

## Purpose

Icon Tracker publishes the visit schedules of traveling wonderworking Orthodox
icons. Guardians and parish priests keep the schedule current; the public, the
embed and the JSON show it under a strict privacy rule.

## Stack

Rails 8.1 (server-rendered ERB, Turbo, Stimulus via importmap, Propshaft, no
Node), SQLite with Solid Queue/Cache/Cable, Active Storage on disk,
`webauthn` (passkeys), `rotp` (TOTP), `paper_trail` (audit trail). Minitest
with fixtures. GitHub Actions builds and publishes the image; the owner
deploys it with Kamal 2 from their own machine (`bin/deploy`). Ruby version:
see `.ruby-version`.

More detail: `docs/architecture.md`, `docs/security.md`,
`docs/deployment.md`, `docs/embedding.md`, `docs/translation.md`.

## Setup

```sh
bin/setup --skip-server   # install gems, prepare the database
bin/rails db:seed         # development sample data (idempotent)
bin/dev                   # http://localhost:3000
```

- No credentials are needed in development or test.
- If gems are installed elsewhere (for example the main checkout's
  `vendor/bundle` when you work in a git worktree), export
  `BUNDLE_PATH=<that path>` and make sure the `bundle` binary is on `PATH`.
- Passkeys only work on exactly `http://localhost:3000` in development.
- Seed users sign in with password `correct horse battery staple` plus a TOTP
  code from the dev-only secret in `db/seeds.rb` (see `README.md`).

## Checks that must pass before every commit

Run all of them with:

```sh
bin/ci
```

`bin/ci` (`config/ci.rb`) runs these steps; run them individually while
iterating:

```sh
bin/setup --skip-server
bin/rubocop
bin/bundler-audit
bin/importmap audit
bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error
bin/rails test
env RAILS_ENV=test bin/rails db:seed:replant
bin/rails test:system   # headless Chrome; downloads it on first run if missing
```

GitHub CI (`.github/workflows/ci.yml`) runs six jobs, all required on
`main`: `scan_ruby` (Brakeman, bundler-audit), `scan_js` (importmap audit),
`lint` (RuboCop), `test` (`bin/rails db:test:prepare test`, then the seed
check), `system_test` (the browser tests in headless Chrome,
`bin/rails test:system`) and `docker_build` (builds and boots the production
image).

## Codebase map

```
app/models/              User, Session, PasskeyCredential, Icon, Parish,
                         IconStewardship, ParishMembership, Visit, Testimony,
                         Invitation. Authorization scopes live here.
app/controllers/
  concerns/authentication.rb    sessions, sign-in and account-setup gates
  concerns/passkey_ceremony.rb  WebAuthn parameter handling
  concerns/cross_origin_reads.rb  CORS for public JSON
  concerns/turnstile_verification.rb  optional Cloudflare Turnstile
  icons_controller.rb, testimonies_controller.rb   public site + JSON
  embeds_controller.rb          the only framable page
  sessions_controller.rb, sessions/   sign-in (passkey, password + TOTP)
  account/                      setup, security, passkeys, password + TOTP
  invitations_controller.rb, invitation_acceptances_controller.rb
  manage/                       /manage (404 authorization pattern)
  admin/                        /admin/users, auth exceptions, disabling
app/serializers/         public JSON (privacy rule in visit_serializer.rb)
app/views/               ERB; embeds/ + layouts/embed.html.erb for the embed
app/javascript/controllers/  passkey_controller.js, turnstile_controller.js
public/embed/v1.js       optional embed auto-height helper (IMMUTABLE)
config/routes.rb         two marked blocks, see "Parallel agents"
config/initializers/     content_security_policy.rb, session_store.rb,
                         webauthn.rb, paper_trail.rb, filter_parameter_logging.rb
config/deploy.yml, .kamal/secrets, Dockerfile   deployment
config/deploy.env.example  every deploy setting (placeholders only)
bin/deploy, bin/backup   deploy / back up from the owner's machine
script/lib/deploy-env.sh   their shared settings loader
.github/workflows/       ci.yml, publish-image.yml, codeql.yml
script/github/           protect-main.sh (rulesets)
test/test_helpers/       session_test_helper.rb, env_test_helper.rb
```

## Invariants (non-negotiable)

1. **Visit privacy rule.** Before `details_public_at` (and for as long as it
   is blank), public HTML, the embed and JSON show only dates, status and
   city/region/country
   (`Visit#public_label`, `Parish#location_label`). Never the parish name,
   address, coordinates, schedule or notes. Public queries start from
   `Visit.publicly_listed` (cancelled visits are never public). Branch on
   `Visit#details_public?`. No live location tracking of any kind: do not add
   fields or features that record where an icon or guardian is. Testimony
   `contact` is never public, in HTML or JSON. Any change touching public
   views, serializers, queries or the embed needs tests for this.
2. **404, not 403, in `/manage`.** Load records through the scopes
   (`Icon.manageable_by`, `Parish.manageable_by`, `Visit.manageable_by`,
   `Testimony.moderatable_by`) so out-of-scope records raise
   `RecordNotFound`. Use `not_found!`, `require_admin!`,
   `require_privileged!` from `Manage::BaseController`. Never
   `Model.find(params[:id])` unscoped in a management controller. (`/admin`
   and `/invitations` currently use whole-area 403 gates; keep record lookups
   inside them scoped too.)
3. **No inline scripts or styles.** The CSP has no `unsafe-inline`. Put JS in
   Stimulus controllers and CSS in `app/assets/stylesheets/`. No `style=`
   attributes, no `on*=` handlers. A genuinely necessary inline `<script>`
   must use `javascript_tag nonce: true` (the only one is in
   `layouts/embed.html.erb`). Third-party origins are not allowed except
   Turnstile's (only when it is configured) and OpenFreeMap's tile server
   (`connect-src`, only on pages that show a map, via the `VisitMap`
   concern). MapLibre and its worker are vendored and served from our own
   origin; never load them from a CDN.
4. **Only `/embed/*` may be framed.** Everything else keeps
   `frame-ancestors 'none'` and `X-Frame-Options: DENY`. Do not relax framing
   anywhere except `EmbedsController`. CORS (`allow_cross_origin_reads`) is for
   public JSON GET endpoints only.
5. **Invite-only accounts.** No sign-up, no self-service password or passkey
   reset, no "forgot password" email. Accounts are created or recovered only
   by accepting an invitation (`Invitation#accept!`). Admins invite anyone;
   guardians invite priests for a parish only. Keep those limits in both the
   controller and the model.
6. **Passkey policy.** Admins and guardians must use passkeys
   (`User#passkey_required?`) unless an admin grants an auth exception with a
   reason at `/admin/users`. The password + TOTP fallback is for priests and
   excepted users only. A password alone never signs anyone in. Keep failure
   messages generic (`Authentication.generic_failure`, one message per language) and keep rate limits
   on every credential endpoint.
7. **PaperTrail on every domain model.** New models get `has_paper_trail`,
   skipping secret columns (see `User`, `Invitation`). `Session` is the
   only exception (`PasskeyCredential` ignores its per-sign-in counters).
   Controllers inherit `set_paper_trail_whodunnit` from
   `ApplicationController`.
8. **No secrets in the repository.** No `credentials.yml.enc`, no
   `master.key`, no real hostnames, IPs or email addresses. Production config
   comes from environment variables (`config/deploy.yml`, `.kamal/secrets`).
   New settings: read `ENV`, add them to `config/deploy.yml`,
   `.kamal/secrets` (if secret), `config/deploy.env.example`,
   `docs/deployment.md`, and the required list in `bin/deploy` if required.
   GitHub holds no deploy secrets and has no access to the server: never
   add an SSH key, server address or app secret to a workflow.
9. **`public/embed/v1.js` is immutable.** Host pages pin it by SRI hash. Never
   edit it, not even whitespace. Changes go in a new `v2.js`, with
   `IconsHelper` (`EMBED_SCRIPT_PATH` and `embed_script_integrity`, which
   hashes the file) and the docs updated.

## Languages

The interface is in English and Russian (`docs/translation.md`). Never put
user-facing text directly in views, controllers, models, mailers or
JavaScript: add it to both `config/locales/<area>.en.yml` and
`<area>.ru.yml` (the Russian following the glossary in
`docs/translation.md`) and use `t`. Show icon text with
`icon.translated(:name)`. The public JSON stays in English
(`render_public_json` takes a block for that reason).

## Adding things

### A model

- Migration with a timestamp later than the newest file in `db/migrate/`
  (the existing ones are dated ahead of the calendar, so a freshly generated
  timestamp can sort before them; check with `ls db/migrate | tail -1`).
- `has_paper_trail`; database constraints (`null: false`, foreign keys,
  unique indexes) as well as validations.
- If users manage it, add a `manageable_by(user)` (or similar) scope that
  returns `all` for admins and narrows for others, and test it in
  `test/models/visibility_scopes_test.rb` or a model test.
- Fixtures in `test/fixtures/` (`fixtures :all` loads them all), and check
  `db/seeds.rb` still loads.

### A controller or route

- Public: `allow_unauthenticated_access`. Everything else is signed-in by
  default. Pages a user must reach before finishing credential setup:
  `allow_incomplete_account_setup`.
- Management: subclass `Manage::BaseController`, load records through a
  scope, use strong params with `params.expect`, and keep field-level rules
  in the controller (see `Manage::VisitsController`).
- Admin-only: subclass `Admin::BaseController`.
- Public JSON: build it in a serializer that applies the privacy rule, and
  add `allow_cross_origin_reads` only for public data.
- Public forms: rate limit them (`rate_limit`), and consider the honeypot and
  `TurnstileVerification`.
- Routes go inside the right marked block of `config/routes.rb`.
- Required tests: unauthenticated access (redirect to sign-in), each role
  in and out of scope (out of scope is 404 in `/manage`), forbidden
  attributes being ignored, the privacy rule for anything public, and
  security headers if you touch framing or CSP
  (`test/integration/security_headers_test.rb`).

## Testing conventions

- Minitest with fixtures: `users(:admin)` (passkey required),
  `users(:guardian)` (stewards `icons(:pokrov)`, has an auth exception),
  `users(:priest)` (member of `parishes(:st_nicholas)`), `users(:other_priest)`
  (another parish). Fixture password: `correct horse battery staple`.
- Controller and request tests are `ActionDispatch::IntegrationTest`.
- `sign_in_as(user)` plants a session cookie and, if the user has no usable
  credential, adds a placeholder passkey so the setup gate stays out of the
  way. `sign_in_as(user, setup_complete: false)` skips that, to test the
  redirect to `/account/setup`. `sign_out` ends it.
- Real ceremonies (`AuthCeremonyTestHelper`): `webauthn_client` /
  `WebAuthn::FakeClient.new("http://localhost:3000")`, `register_passkey`,
  `sign_in_with_passkey`, `enroll_totp`, `current_totp`,
  `sign_in_with_password`.
- `with_rate_limiting { ... }`: the test cache is a null store, so rate limits
  only count inside this block (memory-store backed).
- `with_env("NAME" => "value") { ... }` temporarily sets environment
  variables (loaded by `test_helper.rb`).
- Geocoding: `with_fake_geocoder(address:, city:, census:) { |http| ... }`
  turns geocoding on and answers each service with a canned body (helpers
  `nominatim_match`, `census_match`, `nominatim_none`, `census_none`) or
  raises a given exception. Any other geocoder request fails the test.
- Turnstile: replace `TurnstileVerification.verifier` with a lambda in the
  test and restore it afterwards (see `testimonies_controller_test.rb`);
  never call the network.
- Tests run in parallel; do not depend on test order or shared global state.
- Browser tests live in `test/system` (`bin/rails test:system`, not part of
  `bin/rails test`). `ApplicationSystemTestCase` runs headless Chrome at
  `http://localhost:<port>` and points WebAuthn's allowed origin there.
  `add_virtual_authenticator` gives the browser a passkey store for real
  ceremonies (`user_consenting: false` makes prompts fail);
  `browser_console_errors` returns console errors (CSP violations included)
  since the last call. Browser tests must never touch the network.
- Browser tests of public pages subclass `PublicSystemTestCase`
  (`test/test_helpers/public_system_test_case.rb`): WebGL in software for
  the map, no internet (external requests are blocked; the basemap style is
  a local stub, add others with `@devtools.stub`), and `assert_clean_console`
  for console errors, including those inside cross-origin iframes.
  `EmbedHostServer.page(html)` serves a host page on another origin.

## Commits and pull requests

- Every change reaches `main` through a PR. The owner (code owner in
  `.github/CODEOWNERS`) must approve; PRs are squash-merged.
- Ruleset `main-checks` requires `scan_ruby`, `scan_js`, `lint`, `test`,
  `system_test` and `docker_build` to
  pass on a branch that is up to date with `main`, with no bypass for anyone.
  Ruleset `main` requires the review; only a repository admin may bypass it,
  and only by merging a PR. Nobody can push to `main` directly.
- If you rename a CI job, update `REQUIRED_CHECKS` in
  `script/github/protect-main.sh`.
- Commit messages: imperative subject of 72 characters or fewer, a blank
  line, then a body explaining why (see `CONTRIBUTING.md`).
- Fill in the PR template, including the security impact checklist.
- Dependabot opens grouped PRs on Mondays (prefixes `deps` and `ci`). They
  need the same review. Do not hand-edit `Gemfile.lock` to compete with them.
- Merging to `main` publishes the production image
  (`.github/workflows/publish-image.yml`); the owner then deploys it by hand
  with `bin/deploy`. Treat every merge as a release.

## Parallel agents

- Work in your own git worktree on your own branch. Never edit the main
  checkout or another agent's worktree, and do not use bare `git stash`
  (the stash is shared between worktrees).
- Agree on file ownership before starting: one agent per area
  (for example auth/account, public/embed, `/manage`, admin, CI/deploy,
  docs). Shared files (`app/models/user.rb`, `application_controller.rb`,
  layouts, `config/initializers/`) need coordination.
- `config/routes.rb` is split into marked blocks
  (`# --- Authentication & accounts ---` ... `# --- end authentication ---`
  and `# --- Public, embed & management ---` ... `# --- end public ---`).
  Edit only your own block; add a new marked block for a new area.
- No gem, importmap pin or lockfile changes without coordinating with the
  lead: lockfile conflicts are painful to merge.
- Migrations: each agent uses distinct timestamps (later than the newest
  existing one) and touches separate tables where possible. Regenerate
  `db/schema.rb` from migrations; never hand-merge it.
- Run `bin/ci` on your branch before handing it back.

## Do not

- Weaken the CSP, add `unsafe-inline`, add inline scripts or styles, or load
  scripts or styles from a CDN.
- Allow framing outside `/embed/*`, or add CORS to HTML or write endpoints.
- Return 403, or a different error, for out-of-scope records in `/manage`.
- Show any visit detail before `details_public_at`, show cancelled visits,
  or expose testimony `contact` publicly. Do not add location tracking.
- Add sign-up, password reset emails, magic links, or any account creation
  outside invitations.
- Let admins or guardians sign in with a password without an auth exception,
  or let a password sign in without TOTP.
- Edit `public/embed/v1.js`.
- Commit secrets, `.env` files, real hostnames, IPs or email addresses.
- Use `html_safe` or `raw` on user-supplied text, or render user URLs
  without `http_url`.
- Log personal data: add new sensitive parameter names to
  `config/initializers/filter_parameter_logging.rb`.
- Grant icon-level authority from a stewardship without checking the role:
  use `User#effective_icon_stewardships` / `can_manage_icon?`, which only
  count stewardships while the user is a guardian.
- Push to `main`, merge your own PR, or change CI, the rulesets or deploy
  settings unless that is the task.
- Make claims in content or seeds about the icons' history; the guardians
  write that text.
