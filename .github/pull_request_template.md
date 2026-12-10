## Summary

<!-- What does this change do, and why? Link related issues (e.g. "Fixes #12"). -->

## Testing

- [ ] `bin/ci` passes (or: `bin/rubocop`, `bin/brakeman --no-pager`, `bin/bundler-audit`, `bin/importmap audit`, `bin/rails test`)
- [ ] Tests added or updated
- [ ] Manual testing notes:

## Security impact

Check each item this change touches and explain under Notes.

- [ ] Authentication / authorization: who can edit which schedules, sessions, passkeys (WebAuthn), TOTP
- [ ] Visit-privacy rule: nothing private (unpublished visits, private location details) leaks into public pages, the embed, JSON, or logs
- [ ] CSP / embed: Content-Security-Policy, `frame-ancestors`, the public iframe embed
- [ ] Secrets / config: no secrets, real hostnames, IPs, or email addresses committed
- [ ] Dependencies added or upgraded (gems, importmap pins, GitHub Actions)

Notes:
