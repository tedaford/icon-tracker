# Languages and translation

The interface is in English and Russian. This page explains how the
language is chosen, where the text lives, and the words to use in Russian.

## How the language is chosen

`app/controllers/concerns/localization.rb` picks it for each request:

1. `?locale=en` or `?locale=ru` in the URL. The switcher in the header
   ("English · Русский") links to the current page with it. On the main site
   the choice is kept in a `locale` cookie for a year.
2. The `locale` cookie (main site only).
3. The browser's preferred languages (`Accept-Language`).
4. English.

**The embed** ignores the cookie (it is a third-party frame on the parish's
site). It uses `?locale=` from the snippet, otherwise the visitor's browser
language. A parish whose site is in Russian adds `?locale=ru` to the embed
URL; see `docs/embedding.md`.

**The public JSON** is always in English (dates in `journey[].dates`), so
shared caches can keep one copy per URL. Icon text the guardian wrote in
Russian is in `translations.ru`.

## Text written by people

Guardians may write an icon's name, summary, history and feast days in
Russian too (`name_ru`, `summary_ru`, `history_ru`, `feast_days_ru`). Use
`icon.translated(:name)` in views: it falls back to English when the Russian
is blank. Parish names, visit schedules and notes, and testimonies are shown
as written, in whatever language their author used.

## Where the interface text lives

- `config/locales/<area>.en.yml` and `<area>.ru.yml`, one pair per area
  (`layouts`, `public`, `manage`, `auth`), plus `en.yml` / `ru.yml` for
  shared text (language names, date formats). Active Record attribute names
  and error messages go under `activerecord.` in the area that owns the
  model; Rails' own messages come from the `rails-i18n` gem.
- Views use lazy lookup: `t(".title")` in `icons/show.html.erb` reads
  `icons.show.title`. Controllers do the same for flash messages:
  `t(".notice")` in `Manage::VisitsController#create` reads
  `manage.visits.create.notice`.
- Long prose pages may use one template per language
  (`privacy.en.html.erb`, `privacy.ru.html.erb`); Rails picks the one for
  the current locale.
- JavaScript gets its text from the page: put it under `js.<controller>`
  and pass it with
  `data-<controller>-messages-value="<%= js_messages("<controller>") %>"`
  (a Stimulus Object value). Keep an English fallback in the controller.
- Plurals: English needs `one` and `other`; Russian needs `one`, `few`,
  `many` and `other` (1 ключ, 2 ключа, 5 ключей, 1,5 ключа).
- Dates: `l(date, format: :visit_day)` and `Visit#date_range_label`, never
  `strftime` with month names. A month on its own ("December 2026") uses
  `date.standalone_month_names` (Russian «декабрь», not «декабря»).
- Time zone names (`ApplicationHelper#time_zone_label`) are under
  `time_zones` in `en.yml` / `ru.yml`, keyed by tz database name
  (`"Europe/Moscow"`). Only likely zones are listed (US, Canada, Russia);
  others show the Rails name. A site whose `TIME_ZONE` is missing can add
  its zone to both files.
- The icon page's "Embed this" section takes `?embed_locale=` to choose the
  language written into the snippets it shows.

`test/i18n/locale_files_test.rb` checks that every English file has a
Russian twin with the same keys and placeholders. Development and test raise
on a missing translation; production falls back to English.

## Russian style

- Address the reader as «вы», lower case, as Russian websites do.
- Typographic quotes «…», a dash with spaces « — », the letter «ё» where it
  belongs (учётная запись).
- Buttons are verbs in the infinitive: «Сохранить», «Отправить», «Войти».
- Keep sentences short and plain; many readers are older parishioners.

## Glossary

| English | Russian |
| --- | --- |
| icon; wonderworking icon | икона; чудотворная икона |
| the Theotokos | Богородица; in icon names, Божия Матерь (Покровская икона Божией Матери) |
| traveling icon | путешествующая икона |
| visit (of an icon to a parish) | посещение (прихода иконой) |
| upcoming / past visits | предстоящие / прошедшие посещения |
| schedule | расписание |
| parish | приход |
| church (building) | храм |
| jurisdiction | юрисдикция |
| priest; parish priest (role) | священник |
| guardian (of an icon) | хранитель иконы |
| admin | администратор |
| testimony | свидетельство |
| moderator; to approve / reject | модератор; одобрить / отклонить |
| feast days | дни празднования |
| details (of a visit) | подробности |
| publish | опубликовать |
| map; journey | карта; путь иконы |
| embed (noun / verb) | код для вставки / встроить |
| sign in / sign out | войти / выйти |
| account | учётная запись |
| passkey | ключ доступа |
| password; authenticator app; code | пароль; приложение-аутентификатор; код |
| invitation; invite | приглашение; пригласить |
| privacy | конфиденциальность |

A native speaker familiar with Russian church usage should review new
Russian text before release.
