# Embedding an icon's schedule

Parishes and other sites can show an icon's upcoming visits on their own pages.
There are three ways, from simplest to most flexible:

1. A plain sandboxed `<iframe>` (recommended).
2. The same iframe plus the optional auto-height helper, `/embed/v1.js`.
3. The public JSON endpoints, for sites that want to render the data
   themselves.

The easiest way to get the code is the **Embed this** section at the bottom of
every published icon's page (`/icons/<slug>`). It fills in the right URL, the
icon's name and the current integrity hash, and lets you choose the embed's
language (see [Language](#language)). The snippets below show the same code
with `ICON-TRACKER-HOST` and the Pokrov icon as placeholders.

## What the embed shows

`/embed/icons/<slug>` is a small read-only page with its own minimal layout and
stylesheet. It lists up to 12 upcoming visits of a published icon, soonest
first, and links to the full icon page in a new tab, in the embed's
language.

It follows the same privacy rule as the rest of the public site:

- Cancelled visits are not listed.
- Until a visit's `details_public_at` time, only its dates, status and
  city/region/country are shown, with "Parish and schedule to be announced."
- After that time (or straight away, if no time was set) the parish name,
  address and service schedule appear.

The embed page sets no cookies, is marked `noindex`, and is the only page of
the app that other sites may frame. Unknown or unpublished icons return 404.

Visitors' browsers keep a private copy of the embed and check it on every
page view; when the schedule has not changed the server answers with a short
"not modified" (304) instead of the whole page. There is nothing to set up
on the host page for this.

## Language

The embed is in English or Russian. **It cannot see the language of the page
it is embedded in**: the frame is a separate page, and browsers do not tell it
anything about the host page. So the language is chosen in the snippet:

| Embed URL                                  | Language |
|--------------------------------------------|----------|
| `/embed/icons/pokrov`                      | Each visitor's browser language (`Accept-Language`): Russian for browsers set to Russian, otherwise English |
| `/embed/icons/pokrov?locale=en`            | Always English |
| `/embed/icons/pokrov?locale=ru`            | Always Russian |

- A parish whose site is in Russian should use `?locale=ru`, so that
  visitors whose browsers are set to English still see the schedule in the
  site's language. A bilingual site can use the plain URL, or a different
  snippet on each language's pages.
- The **Embed this** section offers the three choices ("Each visitor's
  browser language", "English", "Русский") and fills in the snippets for the
  one you pick. The iframe's `title` (read by screen readers on your page)
  follows the same choice.
- With the map, combine both parameters: `?locale=ru&map=1`.
- Dates, statuses and headings follow the language. Parish names, addresses
  and service schedules are shown as the parish wrote them. The icon's name
  is shown in Russian if the guardian has written one, otherwise in English.
- A small "English · Русский" switch at the bottom of the embed lets a
  visitor change the language inside the frame (it keeps `?map=1`). The
  choice lasts only while the frame is open: the embed sets no cookie and
  remembers nothing.
- The "full schedule" links carry the embed's language (`?locale=ru`), so
  the visitor arrives at the icon page in the same language. Following such
  a link sets the main site's own `locale` cookie, like choosing a language
  there.

## 1. Plain iframe (recommended)

```html
<iframe src="https://ICON-TRACKER-HOST/embed/icons/pokrov"
  title="Upcoming visits: Pokrov Icon of the Theotokos"
  width="100%" height="480" loading="lazy"
  style="border:0;max-width:100%"
  referrerpolicy="strict-origin-when-cross-origin"
  sandbox="allow-scripts allow-popups allow-popups-to-escape-sandbox"></iframe>
```

- No script runs on your page, and the frame always shows the current
  schedule when it loads.
- `sandbox` without `allow-same-origin` gives the framed page an opaque origin.
  It cannot reach your page, and it gets no cookies or storage of its own.
- `allow-popups` and `allow-popups-to-escape-sandbox` let the "full schedule"
  link open the icon page normally in a new tab.
- Adjust `height` to suit your layout; content that does not fit scrolls
  inside the frame.

## 2. Auto-height helper (optional)

Use this instead if you want the frame to grow or shrink to fit its content:

```html
<iframe data-icon-tracker src="https://ICON-TRACKER-HOST/embed/icons/pokrov"
  title="Upcoming visits: Pokrov Icon of the Theotokos"
  width="100%" height="480" loading="lazy"
  style="border:0;max-width:100%"
  referrerpolicy="strict-origin-when-cross-origin"
  sandbox="allow-scripts allow-same-origin allow-popups allow-popups-to-escape-sandbox"></iframe>
<script src="https://ICON-TRACKER-HOST/embed/v1.js"
  integrity="sha384-..." crossorigin="anonymous" defer></script>
```

The differences from the plain iframe:

- The iframe carries `data-icon-tracker`, which is how the helper finds it.
- The sandbox adds `allow-same-origin`. The framed page then keeps its real
  origin (the Icon Tracker host), so the helper can check that height messages
  really come from that origin. This is safe because the frame is on a
  different site from your page.
- The `<script>` tag loads `/embed/v1.js` with Subresource Integrity.

### The integrity (SRI) step

The `integrity` attribute pins the script to one exact file. If the file
served from the Icon Tracker host ever differed by a single byte, the browser
would refuse to run it, so a compromised server cannot use the helper to run
new code on your page.

- Copy the `integrity` value from the icon page's "Embed this" section. It is
  computed from the file actually being served.
- Keep `crossorigin="anonymous"`. Browsers only check SRI on cross-origin
  scripts fetched in CORS mode; the server sends
  `Access-Control-Allow-Origin: *` for static files so this works.
- `v1.js` never changes once released. Any change ships as a new file
  (`v2.js`), so the hash you copied stays valid. For reference, the hash of
  the released `v1.js` is:

  ```
  sha384-LTVlmgcDXH9C5Zr0LUAupKYiEDkaxU+wKJP3E7NPqf+UuaN6KzHzJpIOSEuxetKp
  ```

  You can check it yourself:

  ```sh
  curl -s https://ICON-TRACKER-HOST/embed/v1.js | openssl dgst -sha384 -binary | openssl base64 -A
  ```

### How it works

The embed page contains a short inline script (allowed by its CSP nonce) that
posts `{ type: "icon-tracker:height", height: <number> }` to the parent window
whenever its content height changes. `v1.js` listens for these messages and
accepts one only if:

- it comes from one of the `iframe[data-icon-tracker]` elements on the page
  (`event.source`),
- its `event.origin` equals that iframe's own origin, and
- the height is a finite number between 0 and 20000.

It then sets that iframe's `style.height`. It reads and runs nothing else.
Without `v1.js` the messages are simply ignored.

### Optional: a map of the upcoming visits

Add `?map=1` to the embed URL (in either snippet) to show a small
interactive map above the list, with a "Play journey" button:

```html
<iframe src="https://ICON-TRACKER-HOST/embed/icons/pokrov?map=1" ...></iframe>
```

If the snippet already has a language, add the map with `&`:
`/embed/icons/pokrov?locale=ru&map=1`.

- It is opt-in because it is heavier: the map library is about 450 kB
  gzipped (cached after the first visit), plus map tiles. Give the frame
  about 320 px more height.
- It follows the privacy rule: a visit whose details are not public yet is
  shown at its city only, never at the parish.
- It works in both sandbox variants above, with or without
  `allow-same-origin`. It uses no cookies or storage of its own.
- Without JavaScript or WebGL 2 the map stays hidden and the list is
  shown as usual.
- The basemap comes from [OpenFreeMap](https://openfreemap.org/) (map data
  © OpenStreetMap contributors, © OpenMapTiles). The framed page loads its
  tiles directly from `tiles.openfreemap.org`, so that service sees the
  visitor's IP address, as any map would.

## 3. JSON

For sites that want to render the schedule themselves:

| URL                       | Contents |
|---------------------------|----------|
| `/icons.json`             | All published icons, each with its upcoming visits |
| `/icons/<slug>.json`      | One published icon: the above plus history, public contact, up to 50 past visits, and approved testimonies |

Both endpoints send `Access-Control-Allow-Origin: *` on GET, so any site can
read them with `fetch()`. The JSON is always in English, whatever `?locale=`
or the browser asks for (dates are ISO 8601); an icon's name, summary,
history and feast days in Russian, where the guardian wrote them, are in
`translations.ru`. No credentials are involved. Unpublished icons
return 404.

Responses carry an `ETag` and `Cache-Control: max-age=60, public`: caches
may reuse them for up to a minute, and a request with `If-None-Match` gets a
304 when nothing has changed. Please don't poll more often than that.

Visits follow the privacy rule. A visit whose details are not yet public
looks like this:

```json
{
  "id": 3,
  "starts_on": "2027-01-19",
  "ends_on": "2027-01-20",
  "status": "tentative",
  "location": "Riverton, WY, US",
  "details_public": false,
  "details_public_at": "2027-01-12T02:06:59Z"
}
```

Once the details are public, `details_public_at` is replaced by `parish`
(name, jurisdiction, address, city, region, country, latitude, longitude,
website), `schedule` and `notes`. Testimonies contain only `id`,
`display_name` ("Anonymous" if none was given), `body` and `submitted_on`;
the submitter's contact details are never included.

## Notes

- Every page, including the embed, uses Rails' `allow_browser versions:
  :modern`. Very old browsers get the "unsupported browser" page instead of
  the schedule.
- No page other than `/embed/*` can be framed: everything else sends
  `frame-ancestors 'none'` and `X-Frame-Options: DENY`.
