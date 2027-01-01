# Kitchen Table (Dura)

Cash-envelope budgeting for a household, built from `PRD.md`. The visual
design follows the `envelopes.html` prototype.

Electronic money (Payoneer, FNB, ...) is swapped for cash, the cash is stuffed
into envelopes, and partners record spends from their phones. When one
envelope's cash pays for another envelope's spend, the app keeps an IOU until
someone squares up.

## Stack

- Ruby 4.0.10, Rails 8.1, PostgreSQL 16+
- Hotwire (Turbo + Stimulus), importmap, no Node build
- Solid Queue / Solid Cache / Solid Cable
- Active Storage for receipts (private S3-compatible bucket in production)
- RubyLLM for the optional money coach

## Running it locally

```sh
# Postgres on 127.0.0.1:5440 (any Postgres works; see DB_* below)
docker run -d --name dura-db --restart unless-stopped \
  -e POSTGRES_USER=dura -e POSTGRES_PASSWORD=dura \
  -p 127.0.0.1:5440:5432 postgres:16-alpine

bin/setup            # installs gems, prepares the DB, starts bin/dev
bin/rails db:seed    # optional: demo@kitchentable.test / password123
```

The schema is `db/structure.sql`, not `schema.rb`. It holds the deferred
`postings_balanced` trigger and the check constraints, which `schema.rb`
cannot express. `pg_dump` must be on your PATH.

Database connection env vars: `DB_HOST` (localhost), `DB_PORT` (5440),
`DB_USER` (dura), `DB_PASSWORD` (dura).

## Tests

```sh
bin/ci               # setup, rubocop, bundler-audit, importmap audit,
                     # brakeman, unit + integration tests, system tests, seeds
bin/rails test       # unit + integration only
bin/rails test:system
```

System tests drive headless Chrome through Cuprite (CDP, no chromedriver).
Point `BROWSER_PATH` at a Chrome/Chromium binary if it is not on the default
path.

## How the money works

- **Integer cents everywhere.** `Money.parse` and `Money.format` are the only
  conversions between input and display.
- **Double-entry ledger.** Every change is an `Entry` with `Posting`s that sum
  to zero. The accounts are envelopes plus `external:income`, `expense`,
  `exchange_cost` and `adjustment`. The model validates the sum, and a deferred
  Postgres constraint trigger checks it again at commit.
- **One write path.** Every write goes through `app/services/ledger/*`:
  `RecordCashIn`, `RecordSpend`, `MoveCash`, `Settle`, `ReconcileCount`,
  `Reverse` and `ReviseSpend`. Each service:
  - resolves ids through the household;
  - locks the envelopes it touches in id order;
  - updates the cached `balance_cents`;
  - after commit, broadcasts Turbo Streams to every member's open table.
- **Entries are immutable.** Undo writes a mirror entry and voids the
  original. Editing a spend means reverse plus re-create, in one transaction.
- **Currencies.** Each envelope holds one currency (`envelopes.currency_code`,
  the household's own by default), and every posting carries its currency.
  An entry's postings sum to zero per currency, which the deferred trigger
  also checks. Money only crosses currencies through `Ledger::Exchange`,
  which posts both sides against `external:exchange`. Rates are exact integer
  ratios (`Money::Rate`); nothing is fetched. Totals are shown per currency,
  with a labelled `≈` home-currency line built from the household's own last
  rates (`Ledger::HomeTotal`). Plain `*_cents` figures in the snapshot, the
  recap, the digest and the coach are home currency only, so a household on
  one currency sees exactly what it did before.
- **IOUs are derived, never stored.** `Ious::Calculator` computes them in one
  SQL query: borrowed spends minus settles, netted per pair of envelopes.
- **Nightly check.** `LedgerVerifyJob` recomputes every balance from the
  postings and reports any drift. Run `LedgerVerifyJob.perform_now(repair: true)`
  to fix it.

## Tenancy

`Current.household` comes from the session and is checked against the user's
memberships on every request. Controllers load records only through
`Current.household` associations. `test/integration/tenancy_test.rb` tries
cross-household ids on every route.

Receipts are served only through `ReceiptsController`, as redirects to signed
URLs that expire after 5 minutes. The default permanent Active Storage routes
are not drawn.

Deleting a household (`Households::DestroyJob`) purges every stored file of
its rows (entry receipts, receipt-scan images; `Households::StoredFiles`).
`bin/rails storage:sweep_orphans` (dry run unless `APPLY=1`) purges files left
by households deleted before that, plus abandoned uploads.

## API and CLI (apps and AI agents)

`/api/v1` is a JSON API with bearer tokens that does what a member does in the
app; every write goes through the same `Ledger::*` services. `cli/dura` is a
zero-dependency command line client for it, built so agents can run the
household's money from a terminal (`dura spend groceries 74.99 Bread`).

- Docs: [docs/api.md](docs/api.md) and [docs/cli.md](docs/cli.md).
- Tokens are sessions with a `token_digest` (SHA-256; the token is shown
  once). Members create them under Your account → Apps and agents, or with
  `POST /api/v1/tokens`, and revoke them in the same place.
- `Idempotency-Key` makes retried writes safe (`idempotency_keys`, 24 hours).
- Tests: `test/integration/api_test.rb` (every endpoint, tenancy,
  idempotency) and `test/cli/dura_cli_test.rb`.
- Public developer docs live at `/developers` (`DeveloperPage`, partials in
  `app/views/developers/pages`), with `/developers/agent.md` (instructions an
  agent reads and follows) and `/cli/dura` (the CLI download). Keep them true
  to the API: `test/integration/developer_pages_test.rb` fails when the docs
  mention a CLI command or API path that doesn't exist.

## AI coach (optional)

Everything works without it. Production runs the coach through OpenRouter
with RubyLLM:

```
COACH_PROVIDER=openrouter            # default
COACH_MODEL=deepseek/deepseek-v4.1-flash   # default; any OpenRouter model id with tool calling
OPENROUTER_API_KEY=...
```

Any other RubyLLM provider works too: set `COACH_PROVIDER` (anthropic, xai,
openai, gemini, deepseek, ...) and its `<PROVIDER>_API_KEY`. The same keys can
come from credentials under `ai:` (`provider`, `model`, `<provider>_api_key`).
Switching away from OpenRouter needs a Legal review of the Privacy Notice
first.

Every chat goes through `AiGate.chat`, which caps output at
`AiGate::DEFAULT_MAX_OUTPUT_TOKENS` (8192) unless the caller passes its own
`max_output_tokens:`. Without a cap OpenRouter prices a request at the
model's full output ceiling, so a thin credit balance rejects even a cheap
receipt read with a 402 "maximum cost exceeds your available credits".

Every request to OpenRouter carries `provider: { data_collection: "deny" }`
plus a pinned `only`/`order` list of US/EU hosts for its model and
`allow_fallbacks: false` (`OpenRouterPrivacy`, applied to all RubyLLM POSTs in
`config/initializers/ruby_llm.rb`), so only those hosts, which don't store or
train on the data, serve it. A model that isn't pinned in
`OpenRouterPrivacy::PROVIDERS` is refused before it is sent, so changing
`COACH_MODEL` or `RECEIPT_MODEL` needs a new pin first. The hosts and their
countries are in `docs/ai-providers.md` (Legal cites it); it is never retried
without the setting.

Other settings:
- `COACH_DAILY_LIMIT` (default 30) caps questions per user per household per
  day.
- Receipt reading is v1.1 and stays off unless `RECEIPT_READING=1`.

The coach only sees a compact JSON of the current household: first names, no
emails. Its tools are bound to that household. Its read tools query; its
`propose_*` tools only draft a card (`CoachProposal`, types in
`app/models/coach/proposals/`), and nothing is written until the asker taps
Confirm, which runs the normal services once. In a chat it can also read the
open shopping lists and draft items for one (`Groceries::AddItems`). Answers
can carry small UI blocks (`Coach::Ui`) built by the server from its own tool
results. See PRD §8.7.

## Guides and release notes

Public guides live at `/guides`: metadata in `config/guides.yml`, bodies in
`app/views/guides/articles/_<slug>.html.erb`. Release notes are guides in the
`Releases` category, listed newest first under "What's new". Every
user-facing feature PR adds or updates a release article in the same PR.

## Production (Coolify)

Deployed on Coolify (project "Dura"): app `dura` built from `main` with the
Dockerfile, Postgres 16 `dura-db`, Garage S3 `dura-s3`, Stalwart for mail.

- Database: `DATABASE_URL` for the primary DB. The Solid Cache/Queue/Cable
  databases are derived from it (`<db>_cache`, `_queue`, `_cable`) and created
  by `db:prepare` on boot. Override with `CACHE_DATABASE_URL` etc.
- Background jobs run inside Puma: `SOLID_QUEUE_IN_PUMA=1`.
- Receipts: `ACTIVE_STORAGE_SERVICE=s3`, `STORAGE_ENDPOINT`, `STORAGE_REGION`,
  `STORAGE_BUCKET`, `STORAGE_ACCESS_KEY_ID`, `STORAGE_SECRET_ACCESS_KEY`. Keep
  the bucket private; browsers upload directly, so it needs CORS for the app
  origin.
- Mail: `SMTP_ADDRESS`, `SMTP_PORT`, `SMTP_USERNAME`, `SMTP_PASSWORD`
  (or `smtp:` in credentials), `MAILER_FROM`, `APP_HOST`.
- Sign in with Muchiround ID (Logto; called Muchiround Visa until 2027-01-01,
  so the setting, route and column names keep `visa`): `VISA_CLIENT_ID`, `VISA_CLIENT_SECRET`,
  optional `VISA_URL` (default `https://id.muchiround.com`) and
  `VISA_REDIRECT_URI` (default `<origin>/auth/visa/callback`). Unset = the Muchiround ID
  buttons stay hidden and email sign-in is the only way in. Register
  `<origin>/auth/visa/callback` as the redirect URI and `<origin>/session/new`
  as the post-sign-out URI on the Muchiround ID app. Users are linked on `visa_sub`;
  email is a link offer only when Muchiround ID says it is verified. Nothing links
  without the link notice (`/auth/visa/confirm`, `/auth/visa/welcome` for new
  people); "Link my account" stores `visa_linked_at` and
  `visa_link_notice_version` (`Visa::LINK_NOTICE_VERSION`). Scopes are exactly
  `openid profile email`. The Logto discovery and key cache is scoped to
  `<client id>@<VISA_URL host>`, so a change of address starts with a clean cache.
- `users.disabled_at` switches an account off (web sign-in of every kind and
  API tokens).
- `RAILS_MASTER_KEY` unlocks credentials, including the Active Record
  Encryption keys (entry notes are encrypted).
- Health check: `GET /up` (exempt from the HTTPS redirect).
