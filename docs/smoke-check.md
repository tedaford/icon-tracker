# Post-deploy smoke check

`script/smoke-check` is a standalone Ruby script (standard library only, no
Rails, no gems) that verifies a running instance serves the public site
correctly after a deploy.

## What it checks

- `/up` returns 200 (health).
- The icon page (`/icons/SLUG`) returns 200 HTML and cannot be framed
  (`X-Frame-Options: DENY`, CSP `frame-ancestors 'none'`).
- The embed page (`/embed/icons/SLUG`) returns 200 and *is* frameable (no
  `X-Frame-Options`, CSP `frame-ancestors *`), including the `?map=1` variant
  whose CSP allows OpenFreeMap tiles.
- Public JSON (`/icons/SLUG.json`, `/icons.json`) returns 200 JSON with
  `Access-Control-Allow-Origin: *`; the embed helper `/embed/v1.js` is served
  as JavaScript with CORS enabled.
- An unknown icon slug returns 404.
- With `--production`, additionally: the icon page sends HSTS, and the HTTP
  version of the icon page redirects with 301/308 to `https://`.

Network errors (connection refused, timeouts) count as a failed check, not a
crash.

## Running it

After `bin/deploy`, run it against the live site, replacing `pokrov`
with any icon slug that exists:

```sh
script/smoke-check https://your-domain.example pokrov --production
script/smoke-check http://localhost:3000 pokrov   # local development server
```

## Exit status

The script prints one line per check (`PASS` or `FAIL` with a reason), then a
summary, and exits `0` if all checks passed, `1` if any failed, `2` for bad
usage. A non-zero exit means something is wrong with the deployment: stop the
rollout and look at the server logs.