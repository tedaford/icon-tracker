# Security policy

## Supported versions

Only the latest deployment of the `main` branch is supported. Fixes are made on `main`; there are no maintained release branches.

## Reporting a vulnerability

Report vulnerabilities privately through GitHub Security Advisories:

1. Go to the repository's **Security** tab.
2. Click **Report a vulnerability**.

Direct link: <https://github.com/tedaford/icon-tracker/security/advisories/new>

**Do not open a public issue, pull request, or discussion for a security problem.** Public reports can expose parishes and private visit details before a fix is deployed.

## What to include

- A description of the issue and its impact.
- Steps to reproduce, or a proof of concept.
- The affected URL, route, or file, if known.
- Any suggested fix or mitigation.

Do not include real personal data or private visit details in your report; use test data where possible.

## What to expect

This project is volunteer-run, so responses are best effort. You can expect:

- An acknowledgement within about 7 days.
- An assessment and, if confirmed, a fix deployed as soon as practical.
- Updates through the advisory as work progresses.

## Scope

Examples of issues we especially want to hear about:

- Authentication or authorization bypass: signing in without valid credentials, bypassing passkey (WebAuthn) or TOTP checks, session fixation or hijacking, or editing visit schedules you are not allowed to edit.
- Visit-privacy leaks: unpublished or private visits, or private location details, appearing in public pages, the embed, JSON responses, or logs.
- Cross-site scripting, Content-Security-Policy bypasses, or clickjacking, especially in the public iframe embed.
- Exposure of secrets or credentials.

Out of scope:

- Issues that require a compromised device or browser.
- Denial of service through high request volume.
- Findings from automated scanners without a demonstrated impact.
- Vulnerabilities in third-party sites that embed the public view.

## Coordinated disclosure

Please give us a reasonable chance to fix the issue before disclosing it publicly. Once a fix is deployed, we will publish the advisory and credit you if you wish.
