# Architecture

Icon Tracker is a conventional, server-rendered Rails 8.1 app. There is no
JavaScript build step (importmap, Turbo, Stimulus) and no external service
besides an SMTP server and, optionally, Cloudflare Turnstile. Everything is
stored in SQLite.

## Stack

| Concern            | Choice |
|--------------------|--------|
| Web                | Rails 8.1, Puma behind Thruster, kamal-proxy in front in production |
| Front end          | ERB views, Turbo, Stimulus via importmap, Propshaft, plain CSS |
| Database           | SQLite (`storage/*.sqlite3`) |
| Jobs, cache, cable | Solid Queue, Solid Cache, Solid Cable, each in its own SQLite database in production |
| Files              | Active Storage on local disk (`storage/`), image variants with libvips |
| Passkeys           | `webauthn` gem plus `app/javascript/controllers/passkey_controller.js` |
| TOTP               | `rotp`, QR codes with `rqrcode` |
| Audit trail        | `paper_trail` (`versions` table) |
| Deploy             | Docker image built by GitHub Actions, published to GHCR, deployed with Kamal 2 from the owner's machine |

## Domain model

Tables are defined in `db/schema.rb` (migrations in `db/migrate/`).

### `users`

Everyone who can sign in. There are no public accounts.

- `role`: `admin`, `guardian` or `priest` (`User::ROLES`). This is the global
  role. Authority over particular icons and parishes lives in the two join
  tables below.
- `webauthn_id`: a random WebAuthn user handle, so the database id is never
  given to authenticators.
- `password_digest`, `otp_secret` (encrypted with Active Record encryption),
  `otp_enabled_at`, `otp_last_used_at`: the password + TOTP fallback. Null
  until the user enrolls. `otp_last_used_at` stores the time step of the last
  accepted code so a code can never be used twice.
- `auth_exception`, `auth_exception_reason`, `auth_exception_granted_by_id`:
  the admin-granted exception that lets an admin or guardian use the fallback
  instead of a mandatory passkey. A reason is required.
- `invited_by_id`, `disabled_at`.

### `sessions`

Server-side login sessions (`Session`). The browser holds only a signed,
HTTP-only `session_id` cookie. Each row records the IP address and user agent.
Sessions expire 30 days after creation (`Authentication::SESSION_TTL`), and a
session whose user is disabled is destroyed when next used.

### `passkey_credentials`

One row per registered passkey: the credential id (`external_id`), the COSE
public key, the signature counter, a user-chosen nickname and `last_used_at`.

### `icons`

The traveling icons: `slug` (used in URLs), `name`, `summary`, `history`,
`feast_days`, `public_contact` (for visit requests; never the guardian's travel
details) and `published`. Unpublished icons are invisible to the public. An
optional image is attached with Active Storage (JPEG, PNG or WebP, under
5 MB, with `card` and `display` variants).

### `parishes`

Host parishes: name, jurisdiction, address, city, region, country, website
and two map points. Parishes are shared reference data, maintained by admins
and guardians.

- `latitude`/`longitude`: the parish building. Public only once a visit's
  details are public.
- `city_latitude`/`city_longitude`: the city's own point, geocoded from city,
  region and country alone and restricted to a settlement. The public map
  shows it while a visit's details are hidden. It is never derived from the
  parish coordinates.
- `location_manual`/`city_location_manual`: the point was placed by hand, so
  the geocoder never overwrites it. Typing coordinates in the form sets the
  flag; clearing them (or unticking it) hands the point back to the geocoder.
- `geocoding_status` (`pending`, `found`, `partial`, `not_found`, `failed`),
  `geocoding_message`, `geocoded_at`: the last lookup's outcome, shown in
  `/manage/parishes`. `geocoded_query` is the address that result came from,
  so an unchanged address is not looked up again.

See [Geocoding](#geocoding) and `app/models/parish/geocoding.rb`.

### `icon_stewardships`

Links a user to an icon they steward. This is what gives a guardian authority
over an icon and all of its visits. Created when an admin's invitation names
an icon.

### `parish_memberships`

Links a user to a parish. This is what gives a priest authority over the
visits that parish hosts. Created when an invitation names a parish.

### `visits`

One stay of an icon at a parish: `starts_on`, `ends_on`, `status`
(`tentative`, `confirmed`, `cancelled`), `schedule` and `notes` (plain text),
and `details_public_at`, the time from which the public may see the parish and
schedule (see [the privacy rule](#the-visit-privacy-rule)).

### `testimonies`

Accounts submitted by the public about an icon, optionally tied to one of its
visits (validated to be a visit of the same icon). `body`, optional
`display_name` (shown publicly), optional `contact` (private, for moderators
only), `consent_to_publish` (must be accepted on create), `status` (`pending`,
`approved`, `rejected`), `reviewed_by_id`, `reviewed_at`.

### `invitations`

The only way an account is created or recovered. `email_address`, `name`,
`role`, optional `icon_id` (grants a stewardship) and `parish_id` (grants a
membership), `invited_by_id` (required), `token_digest` (SHA-256 of the token;
the raw token exists only in the email), `expires_at` (7 days,
`Invitation::TTL`), `accepted_at`.

### `versions`

PaperTrail's audit log. `whodunnit` is the acting user's id, set by
`ApplicationController#user_for_paper_trail`. These models are versioned:
`User` (skipping `password_digest`, `otp_secret`, `otp_last_used_at`),
`Icon`, `Parish`, `IconStewardship`, `ParishMembership`, `Visit`, `Testimony`
and `Invitation` (skipping `token_digest`). `Session` and `PasskeyCredential`
are not versioned.

`config/initializers/paper_trail.rb` widens the YAML safe-load list so
versions with dates, times and decimals can be read back.

### Other tables

Active Storage's three tables, and in production the separate cache, queue and
cable databases (`db/cache_schema.rb`, `db/queue_schema.rb`,
`db/cable_schema.rb`).

## Roles and authorization

| Action | Admin | Guardian | Priest |
|--------|-------|----------|--------|
| Create, delete icons | yes | no | no |
| Edit icons | all | stewarded | no |
| Create, edit, delete parishes | yes | yes (all parishes) | no |
| Create visits | any icon | stewarded icons | no |
| Edit a visit's dates, status, schedule, notes, `details_public_at` | all | visits of stewarded icons | visits at their parishes |
| Move a visit to another icon or parish, delete a visit | all | visits of stewarded icons | no |
| Moderate testimonies | all | about stewarded icons | tied to visits at their parishes |
| Preview an unpublished icon's HTML page | all | stewarded | no (see note) |
| Send invitations | any role, any scope | priests only, parish required, no icon | no |
| See and revoke pending invitations | all | their own | no |
| Manage users, grant auth exceptions, disable accounts | yes (not their own account) | no | no |

Note: stewardships and memberships are checked independently of the role. A
user with an icon stewardship gets the icon-level rights above whatever their
role is (see [Known gaps in security.md](security.md#known-gaps-and-todos)).

### Where it is enforced

- **Sign-in and setup gates**: `app/controllers/concerns/authentication.rb`.
  Every controller requires a session unless it calls
  `allow_unauthenticated_access`. Signed-in users who have no usable
  credential yet are redirected to `/account/setup` (`require_account_setup`)
  unless the controller calls `allow_incomplete_account_setup`.
- **Model scopes** decide which records a user may touch:
  - `Icon.manageable_by(user)`: all for admins, stewarded icons otherwise.
  - `Parish.manageable_by(user)`: all for admins and guardians, none for
    priests.
  - `Visit.manageable_by(user)`: all for admins; visits of stewarded icons or
    at member parishes otherwise. Mirrors `User#can_manage_visit?`.
  - `Testimony.moderatable_by(user)`: all for admins; testimonies about
    stewarded icons or tied to visits at member parishes otherwise.
  - `Invitation.visible_to(user)` and `Invitation.assignable_roles_for(user)`.
  - `User#can_manage_icon?` and `User#can_manage_visit?` for single-record
    checks.
- **`/manage` controllers** (`app/controllers/manage/`) load every record
  through these scopes, so out-of-scope records raise `RecordNotFound` and
  return **404, not 403**. `Manage::BaseController` provides `not_found!`,
  `require_admin!` and `require_privileged!`, which also answer 404. The
  management area therefore never confirms that a record exists.
- **Field-level rules for visits** are in `Manage::VisitsController`: users
  who cannot manage the visit's icon may change only `SCHEDULE_ATTRIBUTES`;
  `icon_id` and `parish_id` (`PLACEMENT_ATTRIBUTES`) and deletion need
  `can_manage_icon?`. A new or moved visit's icon must be in
  `Icon.manageable_by`.
- **Invitation limits** are enforced twice: in
  `InvitationsController#invitation_params` (guardians are forced to `priest`
  with no icon) and in `Invitation` validations (`inviter_has_authority`,
  `invitee_can_be_invited`). The inviter's authority is checked again when
  the invitation is accepted.
- **Whole-area role gates** answer **403**: `Admin::BaseController#require_admin`
  for `/admin/*`, and `InvitationsController#require_inviter` for
  `/invitations`. Individual pending invitations outside a guardian's scope
  are 404 (`Invitation.visible_to(...).find`).
- **Self-protection**: `Admin::BaseController#forbid_self_change` stops an
  admin from changing their own role, exception or disabled state.

## Request areas

`config/routes.rb` is split into two marked blocks: "Authentication &
accounts" and "Public, embed & management".

### Public site

- `GET /` and `GET /icons` (`IconsController#index`): published icons.
- `GET /icons/:slug` (`IconsController#show`): one icon with upcoming visits,
  up to 50 past visits, approved testimonies, the testimony form and the embed
  snippets. Unpublished icons are 404, except that users who can manage the
  icon see an HTML draft preview.
- `POST /icons/:slug/testimonies` (`TestimoniesController#create`): HTML form
  only (other formats get 406). Rate limited to 5 per 10 minutes per IP, with
  a honeypot field (`website`) that pretends success, the consent checkbox,
  and Turnstile when configured (`TurnstileVerification`). Every testimony is
  saved as `pending`. A referenced visit must be publicly listed.
- `GET /up`: health check for kamal-proxy.

### Embed

- `GET /embed/icons/:slug` (`EmbedsController#show`): up to 12 upcoming
  visits in the `embed` layout. This controller is the only one that allows
  framing: it sets `frame-ancestors *` and removes `X-Frame-Options`. It
  starts no session.
- `public/embed/v1.js`: the optional auto-height helper. See
  [embedding.md](embedding.md).

### JSON

- `GET /icons.json` and `GET /icons/:slug.json`, built by
  `app/serializers/icon_serializer.rb` and `visit_serializer.rb`.
- Every visit has a `point` (`{latitude, longitude, precision}` with
  precision `"parish"` or `"city"`, or `null`). `/icons/:slug.json` also has
  `journey`: the map's list of stops, oldest first, each with `order`,
  `dates`, `status`, `timing` (`past`, `current`, `upcoming`),
  `details_public`, `label` and `point`. Views can call
  `IconSerializer#journey` directly (`upcoming_only: true, limit:` for the
  embed).
- `CrossOriginReads` adds `Access-Control-Allow-Origin: *` to JSON GET
  responses only. Unpublished icons are 404 in JSON even for managers.

### Management (`/manage`)

- `/manage` dashboard, `/manage/icons`, `/manage/parishes`, `/manage/visits`,
  `/manage/testimonies` (with `approve` and `reject` member actions).
- Edit pages for icons and visits show their last 10 versions from the audit
  trail.
- There is no pagination.

### Sign-in and account

- `GET /session/new`: the sign-in page.
- `POST /session/passkey/options` and `POST /session/passkey`
  (`Sessions::PasskeysController`): passkey sign-in, usernameless or after
  entering an email address.
- `POST /session` (`SessionsController#create`) then `GET/POST /session/totp`
  (`Sessions::TotpsController`): the password + TOTP fallback.
- `DELETE /session`: sign out.
- `/account/setup`: where users without a usable credential are sent.
- `/account/security`: passkeys (add, rename, remove) and the fallback.
- `/account/passkeys` (+ `/options`), `/account/password` (enroll, replace,
  remove the password + TOTP fallback).

### Invitations

- `/invitations` (index, new, create, destroy): for admins and guardians.
- `GET/POST /invitations/accept`: accepting. The link is
  `?locale=...&token=...` (the invitation's language, then the token). The
  token is moved into the encrypted Rails session at once, and the browser
  is redirected to the bare URL; the language stays, remembered in the
  `locale` cookie.

### Admin (`/admin`)

- `/admin/users` and `/admin/users/:id`: the user list and a user's page,
  with the role selector, the auth exception switch
  (`/admin/users/:id/auth_exception`), disable/enable
  (`/admin/users/:id/disablement`), and the last 50 versions of the user's
  record and of changes the user made.

## Authentication flows

Passkey sign-in (`Sessions::PasskeysController`):

1. The browser asks for options. With an email address, the options list that
   account's credential ids; an unknown email gets a stable decoy id derived
   from `secret_key_base`, so the response does not reveal which accounts
   exist. User verification is required.
2. The browser runs `navigator.credentials.get()` and posts the assertion.
3. The server checks the challenge from the session, finds the credential,
   rejects disabled users, checks that a returned user handle matches the
   credential's owner, verifies the signature and counter, records the use and
   starts a session.

Password + TOTP (`SessionsController`, `Sessions::TotpsController`):

1. The email and password are checked with a constant-cost bcrypt lookup
   (`User.authenticate_with_password`). Only users for whom
   `password_login_allowed?` is true (enabled, fallback allowed, password and
   TOTP both enrolled) move on; everyone else gets the same generic error.
2. The pending user id is kept in the Rails session for 5 minutes. The TOTP
   step accepts a 6-digit code within 15 seconds of drift, never a code at or
   before the last one used, and is rate limited per IP and per user.

Policy (`User`): `passkey_required?` is true for admins and guardians without
an auth exception, and `fallback_login_allowed?` is its opposite.
`account_setup_required?` is true until the user holds a credential they are
allowed to use. A privileged user cannot remove their last passkey.

Sessions (`Authentication`): `start_new_session_for` resets the Rails session
first (against session fixation) and sets a signed `session_id` cookie that is
HTTP-only, `SameSite=Lax` and `Secure` in production. The Rails session cookie
itself (`_icon_tracker_session`, `config/initializers/session_store.rb`) holds
only short-lived ceremony state.

## The visit privacy rule

The rule: before a visit's `details_public_at`, the public, the embed and the
JSON show only its dates, status and city/region/country. Cancelled visits are
not shown publicly at all. A blank `details_public_at` means the details stay
hidden: publishing is always deliberate, either by setting a time or with the
form's "Publish the details now" box (`Visit#publish_details_now`, which stamps
the current time). Times are entered in the site's zone (`TIME_ZONE`, default
UTC), which the visit form names next to the field.

Where it is implemented:

- `Visit#details_public?(now)`: true when `details_public_at` is blank or has
  passed.
- `Visit.publicly_listed`: excludes cancelled visits. Every public query
  starts from it.
- `Visit#public_label` and `Parish#location_label`: the dates plus city,
  region and country, safe to show in any state.
- `app/views/icons/_visit.html.erb`: the HTML page, branching on
  `details_public?`.
- `app/views/embeds/show.html.erb`: the same branch in the embed.
- `app/serializers/visit_serializer.rb`: JSON includes `parish`, `schedule`
  and `notes` only when `details_public?`. `VisitSerializer#point` (the map
  point, also used by `IconSerializer#journey`) is the parish's coordinates
  only when `details_public?`; otherwise the city point, or `null`. It never
  falls back to the parish point, and nothing in between (no rounded or
  offset parish coordinates) is ever published.
- `app/views/testimonies/_form.html.erb`: the visit picker lists only
  publicly listed visits that have begun, labelled with `public_label`.

Related public-data rules: testimonies are public only when `approved`
(`Testimony.publicly_visible`), and only `display_name`, `body` and the date
are ever rendered or serialized, never `contact`.

Tests: `test/integration/public_icons_test.rb`,
`test/integration/embed_test.rb`, `test/models/visit_test.rb`,
`test/models/visibility_scopes_test.rb`.

The app has no live location tracking: a visit's place is its host parish,
entered by hand, and nothing records where an icon or its guardian is between
visits. Map points belong to parishes, not to visits or icons.

Why a separately geocoded city point and not rounded parish coordinates:
rounding or snapping the parish point to a grid is still a function of the
private point. In a large city a 0.1° cell narrows the parish to a district;
in a small town the cell centre lands in a field or the next town, and cells
near a boundary reveal which side the parish is on. Random jitter averages
away over repeated visits. The city point depends only on the public label
(city, region, country), so anyone could compute it from what the page
already shows; it adds no information. In a town with a single Orthodox
parish the label itself already identifies it; that is a limit of the
city-level rule, not of the map.

## Geocoding

`app/services/geocoder.rb` (Net::HTTP, no gem) looks up both points:

- **OpenStreetMap Nominatim** (`nominatim.openstreetmap.org`), worldwide,
  structured queries. The city lookup sends only city, state and country with
  `featureType=settlement` and rejects anything finer than a settlement
  (`place_rank` above 20); the address lookup requires at least street level
  (`place_rank` 26 or more).
- **US Census Geocoder** (`geocoding.geo.census.gov`, `Public_AR_Current`
  benchmark): fallback for US street addresses that Nominatim cannot match
  or cannot be reached for. Not used for cities or outside the US.
- Editors can always type or correct either point by hand.

Nominatim usage policy: an identifying User-Agent (`GEOCODER_USER_AGENT`,
else `IconTracker/1.0 (+https://APP_HOST)`; never a personal email), at most
one request per second (`Geocoder::Throttle` per process, plus a Solid Queue
concurrency limit of one `GeocodeParishJob` at a time), results cached in
`Rails.cache` (30 days; "no match" for a day) as well as stored on the
parish, single lookups only, no autocomplete. Results are OpenStreetMap data
(ODbL): the public map must credit "© OpenStreetMap contributors". Timeouts:
5 s to connect, 10 s to read.

Geocoding is off when no User-Agent can be built (no `GEOCODER_USER_AGENT`
and no `APP_HOST`), which is the default in development and tests; the form
then says so and editors type coordinates. It can also be switched off:

- **At runtime by an admin** at `/admin/settings` (the `SiteSetting` row,
  with a required reason, audited by PaperTrail). This is the emergency
  switch: it takes effect immediately, with no redeploy. Queued jobs check it
  again before making a request.
- **On the server** with `GEOCODING_DISABLED=true`, which overrides the admin
  switch (`Geocoder.disabled_by_environment?`).

`GeocodeParishJob` is queued after commit when a parish is created, its
address/city/region/country changes, a manual flag is cleared, or the editor
ticks "look the address up again". It skips an unchanged address, discards a
result if the address changed meanwhile, never touches a manual point, and
clears a stale automatic point when the new address is not found. Service
errors are retried twice (polynomial backoff); then the parish is marked
`failed`. `Geocoder::Error#reason` (`http_error`, `timeout`, `unreachable`,
`unreadable`, `unknown`) is stored as `failed:<reason>` and worded in the
reader's language by `Parish#geocoding_message`; the technical message
(host, HTTP status, exception class) goes only to the log. Geocoder writes go through PaperTrail like any
edit, with no whodunnit ("System" in the audit view).

## Background jobs and mail

- **Solid Queue** runs inside Puma in production (`SOLID_QUEUE_IN_PUMA` in
  `config/deploy.yml`, `plugin :solid_queue` in `config/puma.rb`), using the
  `queue` database. `config/queue.yml` has one dispatcher and one worker
  process with 3 threads.
- **Jobs**: `GeocodeParishJob` (see [Geocoding](#geocoding)), invitation
  emails (`InvitationMailer#invite` sent with `deliver_later`) and Active
  Storage's own analysis, variant and purge jobs. `config/recurring.yml` clears finished
  Solid Queue jobs every hour in production.
- **Mail**: SMTP configured from `SMTP_ADDRESS`, `SMTP_PORT`, `SMTP_USERNAME`
  and `SMTP_PASSWORD` (`config/environments/production.rb`), with STARTTLS.
  The From address is `MAIL_FROM` (`ApplicationMailer`). Delivery errors raise
  inside the job, so a failed send shows up as a failed Solid Queue job. The
  invitation email is the only email the app sends.
- **Development** uses Rails' default in-process job adapter and has no mail
  delivery set up (delivery errors are ignored). To get an invitation link
  locally, create the invitation in the console; see the README.
- **Rate limits** (`rate_limit` in controllers) count in `Rails.cache`: Solid
  Cache in production, a memory store in development, a null store in tests.

## HTTP caching

The anonymous public endpoints answer conditional GETs
(`PublicHttpCaching`, used by `IconsController` and `EmbedsController`):

| Endpoint | `Cache-Control` | ETag |
|----------|-----------------|------|
| `/icons.json`, `/icons/:slug.json` | `max-age=60, public` | digest of the JSON body |
| `/embed/icons/:slug` (with or without `?map=1`) | `max-age=0, private, must-revalidate` | digest of the HTML with the CSP nonce removed |

- The ETag is always derived from the output itself, never from
  `updated_at`: the output also changes with the clock alone (a visit's
  details become public when `details_public_at` passes; visits move from
  upcoming to current to past). A body-based ETag changes the moment the
  output does, including after a deploy that changes markup or asset URLs.
  The server still runs the queries and renders on a revalidation; a 304
  only saves sending the body.
- JSON has no per-request content and sets no cookies, so Thruster (and any
  CDN) may keep it for up to a minute. A change, including a visit's details
  being hidden again, can therefore take up to a minute to reach every
  reader.
- The embed HTML carries a per-request CSP nonce, so it is `private`: a
  shared cache must never hand one viewer's nonce to another. The browser
  revalidates it on every load and gets a 304 when nothing changed. Rails
  sends no `Content-Security-Policy` header with a 304
  (`ActionDispatch::ContentSecurityPolicy::Middleware`), so the browser keeps
  the header and body it cached together, whose nonces match.
- These responses never set a cookie. The full icon page (`/icons/:slug`) is
  not cached this way: it carries the testimony form's CSRF token.

## Security headers

- `config/initializers/content_security_policy.rb`: a strict CSP
  (`default-src 'self'`, no `unsafe-inline` or `unsafe-eval`, a fresh random
  nonce per request for scripts and styles, `frame-ancestors 'none'`,
  `X-Frame-Options: DENY`). The Turnstile origin is added only when
  `TURNSTILE_SITE_KEY` is set. Static files in `public/` are served with
  `Access-Control-Allow-Origin: *` so `v1.js` can be loaded with SRI.
- `config/initializers/filter_parameter_logging.rb`: parameters filtered from
  logs.
- Production forces HTTPS and sends HSTS (`config.force_ssl`); only `/up` is
  exempt from the HTTP-to-HTTPS redirect.
- Host authorization (`config.hosts`) accepts only `APP_HOST` (and any host
  for `/up`). Optional `APP_HOST_ALIASES` (comma-separated, e.g. a `www.`
  name) are answered with a 301 to `https://APP_HOST` with the same path and
  query by `AliasHostRedirect` (`lib/middleware/`), which runs before host
  authorization, so no session, CSRF token or passkey ceremony ever starts
  on an alias. Any other host is still refused.

## Site name

`SITE_NAME` (optional, default "Icon Tracker") is the name the site shows:
page titles, the header, `application-name`, the invitation email, the
passkey relying-party name and the authenticator-app label
(`Rails.configuration.x.site_name`, the `site_name` helper). The software is
still Icon Tracker: when the names differ, the footer says "<site> runs Icon
Tracker, free software under the GNU AGPL…".

## Time zone

`TIME_ZONE` (optional, default `UTC`) sets `config.time_zone`
(`config/application.rb`). It takes a Rails zone name such as
`Eastern Time (US & Canada)` or an IANA name such as `America/New_York`; an
unknown name stops the app at boot (`IconTracker.time_zone_from_env`) rather
than quietly falling back to UTC. It matters for the privacy rule: the
"Publish details at" time people type in `/manage` is read in this zone (the
form names it), and "today" for upcoming, current and past visits
(`Date.current`, `VisitSerializer#timing`) follows it. Times are stored in
UTC, `/manage` shows them with the zone's abbreviation, and the JSON always
gives `details_public_at` in UTC (`…Z`).

## Main files to read

| File | Why |
|------|-----|
| `config/routes.rb` | Every URL, in two marked blocks |
| `app/models/user.rb` | Roles, passkey policy, fallback login, TOTP, credential reset |
| `app/models/visit.rb` | Privacy rule helpers and the `manageable_by` scope |
| `app/models/invitation.rb` | Who may invite whom, token handling, `accept!` |
| `app/models/icon.rb`, `parish.rb`, `testimony.rb` | The other scopes |
| `app/controllers/concerns/authentication.rb` | Sessions and the sign-in and setup gates |
| `app/controllers/sessions/passkeys_controller.rb` | Passkey sign-in |
| `app/controllers/manage/base_controller.rb` | The 404 authorization pattern |
| `app/controllers/manage/visits_controller.rb` | Field-level authorization |
| `app/controllers/embeds_controller.rb` | The one framable page |
| `app/serializers/visit_serializer.rb` | Privacy rule in JSON, including the map point |
| `app/services/geocoder.rb`, `app/models/parish/geocoding.rb` | Geocoding and the manual override |
| `config/initializers/content_security_policy.rb` | CSP, framing, CORS for static files |
| `app/javascript/controllers/passkey_controller.js` | Browser side of the WebAuthn ceremonies |
| `public/embed/v1.js` | The auto-height helper (immutable) |
| `test/test_helpers/session_test_helper.rb` | How tests sign in and run real ceremonies |
| `config/deploy.yml`, `.kamal/secrets`, `bin/deploy`, `bin/backup`, `.github/workflows/` | Deployment and backups |
