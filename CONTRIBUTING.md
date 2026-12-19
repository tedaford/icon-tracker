# Contributing to icon-tracker

Thank you for your interest in improving icon-tracker. Bug reports, icon requests, documentation fixes, and code changes are all welcome.

## License

icon-tracker is licensed under the GNU Affero General Public License v3.0 or later (AGPL-3.0-or-later). By submitting a contribution, you agree that it is licensed under the same terms. See [LICENSE](LICENSE).

## Security issues

Do not report security vulnerabilities in public issues or pull requests. Follow [SECURITY.md](SECURITY.md) instead.

## Prerequisites

- Ruby, at the version in [`.ruby-version`](.ruby-version)
- SQLite
- libvips

## Local setup

```sh
bin/setup
```

`bin/setup` installs gems, prepares the database, and starts the development server with `bin/dev`. To set up without starting the server:

```sh
bin/setup --skip-server
```

Development and test need no credentials. Active Record encryption uses fixed, non-secret keys in those environments. Production reads all secrets from the environment; see `.kamal/secrets`.

## Running checks

Run everything with:

```sh
bin/ci
```

`bin/ci` runs setup, RuboCop, bundler-audit, the importmap audit, Brakeman, the test suite, and seeds. You can also run checks individually:

```sh
bin/rubocop
bin/brakeman --no-pager
bin/bundler-audit
bin/importmap audit
bin/rails test
```

GitHub CI runs the same checks as the jobs `scan_ruby`, `scan_js`, `lint` and `test`, plus `system_test` (browser tests) and `docker_build` (the production image). All six are required status checks.

## Workflow

- `main` is protected. All changes, including the maintainer's own, go through pull requests.
- Fork the repository, create a branch, and open a pull request from that branch.
- A pull request needs passing CI and an approving review from the code owner (@tedaford) before it can be merged.
- Pull requests are squash-merged, keeping a linear history. Branches are deleted automatically after merge.
- Fill in the pull request template, including the security impact checklist.

## Commit messages

- Keep commits small and focused.
- Subject line in the imperative mood, 72 characters or fewer, e.g. `Add visit export`.
- Leave a blank line, then a body that explains why the change is needed.
- Reference issues where relevant, e.g. `Fixes #12`.
- Conventional-commit prefixes are not required. (Dependabot uses `deps` and `ci` prefixes for its own pull requests.)

## Visit privacy

Some visit details must never be exposed publicly. Unpublished or private visits, and private location details, must not leak into public pages, the embed, JSON responses, or logs. Keep this visit-privacy rule in mind for any change that touches queries, views, serializers, or the embed, and add tests that cover it.

## Deployment

GitHub Actions only runs CI and publishes the production image to GHCR. The owner deploys it with Kamal 2 from their own machine (`bin/deploy`); GitHub has no access to the server and holds no deploy secrets. Forks deploy their own copy the same way; see [docs/deployment.md](docs/deployment.md).

Never commit real hostnames, IP addresses, email addresses, or secrets. Keep them in your private deploy settings file (`~/.config/icon-tracker/deploy.env`, see `config/deploy.env.example`), never in the repository or in GitHub.
