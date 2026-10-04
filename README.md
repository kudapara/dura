# Kitchen Table (Dura)

Cash-envelope budgeting for a household, built from `PRD.md`. The visual
design follows the `envelopes.html` prototype.

Electronic money (Payoneer, FNB, ...) is swapped for cash, the cash is stuffed
into envelopes, and partners record spends from their phones. When one
envelope's cash pays for another envelope's spend, the app keeps an IOU until
someone squares up.

## Stack

- Ruby 4.0.3, Rails 8.1, PostgreSQL 16+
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

## AI coach (optional)

Everything works without it. To enable it, add the following to credentials
(`bin/rails credentials:edit`):

```yaml
ai:
  provider: anthropic        # or xai, openai, gemini
  model: claude-sonnet-4-6
  anthropic_api_key: ...
```

ENV fallbacks: `COACH_PROVIDER`, `COACH_MODEL`, `ANTHROPIC_API_KEY`,
`XAI_API_KEY`, `OPENAI_API_KEY`, `GEMINI_API_KEY`.

Other settings:
- `COACH_DAILY_LIMIT` (default 30) caps questions per user per household per
  day.
- Receipt reading is v1.1 and stays off unless `RECEIPT_READING=1`.

The coach only sees a compact JSON of the current household: first names, no
emails. Its tools are read-only and bound to that household.

## Production

- `config/deploy.yml` (Kamal) is still the generator default and has to be
  filled in.
- Receipts: `ACTIVE_STORAGE_SERVICE=s3` with `STORAGE_BUCKET`,
  `STORAGE_ENDPOINT`, `STORAGE_REGION` and `storage.access_key_id` /
  `secret_access_key` in credentials. Keep the bucket private and versioned.
- Mail: `smtp:` in credentials, `MAILER_FROM`, `APP_HOST`.
- Active Record Encryption keys (entry notes are encrypted) live in
  credentials. The production credentials need their own keys.
