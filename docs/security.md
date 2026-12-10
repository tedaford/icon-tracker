# Security: threat model and mitigations

This document describes what Icon Tracker protects, from whom, and how the
code as built does it. To report a vulnerability, follow
[SECURITY.md](../SECURITY.md), not a public issue.

## What is worth protecting

- **People and the icon.** A wonderworking icon is precious, and its guardian
  travels with it. Knowing exactly where and when they will be, earlier than
  the guardian chooses, could help someone plan a theft or harm.
- **Schedule integrity.** A forged or altered visit could send pilgrims to the
  wrong place or embarrass a parish.
- **Accounts with authority.** Admins and guardians can change any schedule
  in their scope and invite others.
- **Personal data.** Testimony contact details, users' names and email
  addresses, and the IP addresses and user agents stored with sessions.
- **Parish websites** that embed the schedule.

## Account takeover and phishing

Threat: someone signs in as an admin, guardian or priest, by phishing,
password guessing, a stolen recovery link or a hijacked session.

Mitigations:

- **Passkeys are the primary login** (`webauthn` gem,
  `Sessions::PasskeysController`). They are bound to the site's origin
  (`config/initializers/webauthn.rb`: `https://APP_HOST` in production), so a
  look-alike domain cannot use them. User verification is required for
  registration and sign-in, registration requires a discoverable credential,
  the signature counter is checked, and a returned user handle must match the
  credential's owner.
- **Admins and guardians must use a passkey** (`User#passkey_required?`).
  Their password + TOTP path is closed even if a password digest exists
  (`User#password_login_allowed?`). They cannot remove their last passkey.
- **The auth exception** (`/admin/users/:id`, `Admin::AuthExceptionsController`)
  lets an admin allow password + TOTP for one admin or guardian who truly
  cannot use a passkey. It requires a written reason, records who granted it,
  and every grant or revocation is in the PaperTrail audit log. Admins cannot
  grant one to themselves. When it is revoked, a user without a passkey is
  sent to passkey setup on their next request.
- **The fallback is two factors, never one.** Priests, and privileged users
  with an exception, may sign in with a password (at least 12 characters,
  bcrypt) followed by a TOTP code. The code step accepts each code at most
  once (`otp_last_used_at`), allows 15 seconds of clock drift, and expires
  5 minutes after the password step.
- **No account enumeration.** Every failed sign-in shows the same message.
  The password lookup costs one bcrypt hash whether or not the account exists.
  Passkey options for an unknown email return a stable decoy credential id.
- **Rate limits** on every credential endpoint: password step 10 per 3
  minutes per IP; TOTP step 10 per 3 minutes per IP and 5 per 5 minutes per
  pending user; passkey options and sign-in 20 per 3 minutes; passkey
  registration 20 per 3 minutes; password enrollment 10 per 3 minutes;
  invitation acceptance 10 per 3 minutes.
- **No self-service password reset** and no public sign-up, so there is no
  reset email to intercept and no open door to create accounts. Recovery is a
  fresh invitation from an admin (or, for priests, a guardian), which wipes the
  account's old passkeys, password, TOTP and sessions when accepted
  (`User#reset_credentials!`).
- **Invitation tokens**: 32 random bytes, stored only as a SHA-256 digest,
  valid for 7 days and once. On arrival the token is moved from the URL into
  the encrypted Rails session and the browser is redirected, so it does not
  stay in the address bar, history or `Referer`. The inviter's authority is
  checked again at acceptance, a disabled account cannot be re-invited, and
  only admins can re-invite an admin or guardian (otherwise a guardian could
  reset a privileged account).
- **Sessions** are server-side rows. The browser gets a signed, HTTP-only,
  `SameSite=Lax` cookie (`Secure` in production). Sessions end 30 days after
  sign-in, the Rails session is reset at sign-in (against fixation), and
  disabling a user destroys all of their sessions at once.
- **Admins cannot change their own account** (role, exception, disabled
  state): another admin has to. An admin cannot grant themselves the password
  exception or lock themselves out.
- **CSRF**: Rails' forgery protection is on; the passkey JavaScript sends the
  CSRF token with its JSON requests.

Residual risk: TOTP can be phished by a real-time relay site. That is why the
fallback is limited to priests and to explicit, recorded exceptions.

## A compromised embed host

Threat: a parish website that embeds the schedule is hacked or hostile.

Mitigations:

- The recommended embed is a **sandboxed iframe without `allow-same-origin`**.
  The framed page runs in an opaque origin and has no access to Icon Tracker
  cookies; Icon Tracker reads nothing from the host page.
- The embed page is read-only and stateless: no forms, no session, no
  cookies. Framing it gives an attacker nothing to click on.
- **Only `/embed/*` can be framed.** Every other response sends
  `frame-ancestors 'none'` and `X-Frame-Options: DENY`, so a hostile site
  cannot frame the sign-in or management pages for clickjacking. This is
  covered by `test/integration/security_headers_test.rb`.
- The optional `v1.js` helper accepts only messages from a marked iframe,
  from that iframe's own origin, carrying a finite number between 0 and
  20000, and does nothing but set that iframe's height.

A hacked host can of course show something else in place of the frame. That
is outside this app's control.

## A compromised Icon Tracker server

Threat: the server or the deploy pipeline is taken over.

Why the iframe is the primary embed: if parishes loaded a script from this
server, a compromised server could run arbitrary JavaScript on every parish
website. With a sandboxed iframe it controls only the content inside the
frame, which cannot reach the host page or navigate it.

- The auto-height helper is a script, so it is pinned with **Subresource
  Integrity**: the host page carries the SHA-384 hash, and the browser
  refuses any other file. `public/embed/v1.js` is **immutable once
  released**; changes ship as `v2.js`, so every pinned hash stays valid and a
  changed `v1.js` would simply stop running.
- The auto-height iframe adds `allow-same-origin`. The frame then runs as the
  Icon Tracker origin, which is still a different site from the host page, so
  it still cannot reach the host page. Both variants allow popups (for the
  "full schedule" link), so a compromised server could open new tabs on user
  clicks.
- Stored data: passkeys are public keys only; passwords are bcrypt hashes;
  TOTP secrets are encrypted with Active Record encryption (the keys are in
  the server's environment, so this protects backups and database copies
  more than a live compromise); invitation tokens are stored as digests (but
  see the queue note under known gaps).
- The deploy pipeline needs a merged PR with green CI, and can additionally
  require approval of the `production` environment (see
  [deployment.md](deployment.md)).

## Physical safety of the icon and guardian

- **The visit privacy rule.** Until a visit's `details_public_at`, the
  public HTML, the embed and the JSON show only the dates, the status and
  the city/region/country. The parish name, address, coordinates, schedule
  and notes appear only after that time. A blank `details_public_at` means
  "public now", so editors must set it to hold details back. Implementation:
  [architecture.md](architecture.md#the-visit-privacy-rule).
- **Cancelled visits are never shown publicly**, so a cancellation for safety
  reasons does not advertise itself.
- **There is no live location tracking.** A visit's place is a parish entered
  by hand. The app stores no position of the icon or the guardian, no travel
  route and no lodging. The icon's `public_contact` is for visit requests and
  must not be the guardian's travel details.
- Once a visit's details are public, its `schedule` and `notes` are public
  too (the visit form says so next to the notes field). Editors should not
  put lodging or travel arrangements there.
- Out-of-scope users cannot even confirm that a visit exists: `/manage`
  answers 404 for records outside a user's scope.

## Spam and abuse

Public input is limited to the testimony form (`TestimoniesController`):

- Rate limited to 5 submissions per 10 minutes per IP.
- A hidden honeypot field (`website`). A filled-in honeypot gets the normal
  success message and nothing is saved.
- A required consent checkbox.
- Optional Cloudflare Turnstile, enabled when both `TURNSTILE_SITE_KEY` and
  `TURNSTILE_SECRET_KEY` are set. It fails closed: a missing token, a network
  error or an unexpected reply rejects the submission.
- HTML form submissions only; JSON posts are refused.
- Length limits (body 5,000, name 100, contact 200 characters).
- **Moderation before publication**: every testimony starts `pending`, and
  only `approved` ones are shown.
- Output is plain text: testimony and visit text is HTML-escaped and only
  paragraph breaks are kept. Parish website links are rendered only if they
  are well-formed http(s) URLs, with `rel="noopener nofollow"`.

Rate limits are per IP, so a distributed flood can still fill the moderation
queue; moderation keeps it from reaching the public.

## Personal data in testimonies

- `contact` is optional and private. It is shown only to users who may
  moderate that testimony (`Testimony.moderatable_by`), on
  `/manage/testimonies`, and is never rendered on public pages or included in
  JSON. The tests check both.
- `display_name` is optional; without it the testimony is attributed to
  "Anonymous".
- The consent checkbox records that the submitter agreed to publication.

Limits to be aware of:

- `contact` is also copied into the PaperTrail `versions` table.
- There is no deletion or retention policy for testimonies: rejected ones,
  with their contact details, are kept.
- Request parameters are logged at the default `info` level, and
  `testimony[contact]` is not in `filter_parameters` (see known gaps).

## Supply chain

- **Dependabot** (`.github/dependabot.yml`): weekly updates for Bundler, GitHub
  Actions and the Dockerfile, with minor and patch updates grouped per
  ecosystem. Dependabot security updates and vulnerability alerts are turned
  on by `script/github/protect-main.sh`.
- **bundler-audit** (`bin/bundler-audit`, CI job `scan_ruby`): known
  vulnerabilities in gems. Ignored advisories go in `config/bundler-audit.yml`.
- **importmap audit** (`bin/importmap audit`, CI job `scan_js`): known
  vulnerabilities in pinned JavaScript packages.
- **Brakeman** (CI job `scan_ruby`): static analysis, failing on any warning.
- **CodeQL** (`.github/workflows/codeql.yml`): Ruby, JavaScript (including
  `public/embed`) and the Actions workflows, on every PR, on pushes to `main`
  and weekly. It is not a required status check.
- **Review**: every change to `main` goes through a PR, needs green CI
  (`scan_ruby`, `scan_js`, `lint`, `test`) with no bypass, and needs the code
  owner's approval (only the owner may bypass that review, and only through a
  PR).
- Workflows run with `contents: read` by default; only the deploy job gets
  `packages: write`. Checkouts use `persist-credentials: false`.
- Secret scanning and push protection are enabled by `protect-main.sh`.

## Secrets handling

- **No secrets in the repository.** There is no `config/master.key` and no
  `credentials.yml.enc`. `.kamal/secrets` only names environment variables.
  `config/deploy.yml` reads hosts, domains and addresses from the environment
  too, so the public repository holds no real hostnames, IPs or emails.
- Development and test use fixed, non-secret Active Record encryption keys
  (`config/application.rb`), so contributors need no credentials.
- In production every secret comes from GitHub Actions secrets, passed to
  Kamal as environment variables. The deploy job fails early, naming any
  missing variable or secret.
- SSH: a dedicated deploy key, and a pinned `known_hosts` entry with
  `StrictHostKeyChecking yes`, so the deploy cannot be redirected to another
  host.
- **Back up the Active Record encryption keys** separately from the database.
  Without them the TOTP secrets cannot be decrypted and every fallback user
  needs a new invitation. Rotating `SECRET_KEY_BASE` signs everyone out.
- CI needs no secrets, so PRs from forks and from Dependabot run without them.

## Known gaps and TODOs

Open items, roughly in order of importance:

1. **Testimony contact details are written to the production log.**
   `config/initializers/filter_parameter_logging.rb` filters `email`,
   `token`, `passw`, `otp` and others, but not `contact`, so
   `testimony[contact]` appears in the request parameters logged at `info`.
   The TOTP `code` parameter is not filtered either (lower impact, as each
   code is single-use).
2. **Removing a role does not remove icon or parish authority.**
   `Icon.manageable_by`, `Visit.manageable_by`, `Testimony.moderatable_by`
   and `User#can_manage_icon?` check stewardships and memberships without
   looking at the role. A guardian demoted to priest keeps full control of
   their icon's visits (including moving and deleting them) and can still
   moderate its testimonies. There is no UI to remove a stewardship or
   membership; today that takes the console.
3. **The invitation token sits in Solid Queue job arguments** until the email
   job is cleared. Finished jobs are deleted by the hourly task in
   `config/recurring.yml` once Solid Queue's retention period has passed;
   failed jobs keep the token until they are discarded. With
   `RAILS_LOG_LEVEL=debug` the full email, including the link, is also logged.
4. **Passkey browser code is untested in a real browser.** The ceremonies are
   covered by server-side tests using `WebAuthn::FakeClient`, but there are no
   system tests for `passkey_controller.js`.
5. **No session management UI.** Users cannot list or revoke their other
   sessions. Today only disabling the account or accepting a new invitation
   ends them.
6. **Passkey and session changes are not audited.** `PasskeyCredential` and
   `Session` have no PaperTrail, so adding or removing a passkey and signing in
   leave no audit record.
7. **No passkey autofill.** The email field has `autocomplete="username
   webauthn"`, but the JavaScript does not use conditional mediation.
8. **`details_public_at` is in UTC.** There is no per-user time zone; editors
   must convert local times.
9. **Rate limits are tested with a memory-store helper** (`with_rate_limiting`)
   because the test cache is a null store. They have not been exercised
   against Solid Cache.
10. **No pagination in `/manage`.** Lists load every record in scope.
11. **No testimony retention policy**, and contact details persist in
    `versions`.
12. **The Ruby base image is not bumped by Dependabot**: the Dockerfile builds
    its tag from `ARG RUBY_VERSION`. Bump `.ruby-version` and the Dockerfile
    `ARG` together by hand.
13. **`/admin` and `/invitations` answer 403**, unlike `/manage`'s 404. These
    are whole-area role gates, so they reveal only that the area exists.
14. **No Host header allowlist** (`config.hosts` is not set in production).
    kamal-proxy only routes requests for `APP_HOST`, which limits the impact.
15. **GitHub Actions are pinned to version tags**, not commit SHAs. Dependabot
    keeps them current.
16. **The first admin account can only be created from the Rails console.**
    See [deployment.md](deployment.md#create-the-first-admin).
