# Dura notifications: what to notify and how

Status: **phases 1, 2 and 3 built** (phase 1 on 2026-12-21, phases 2 and 3 on 2026-12-22) on the recommended answer to each decision below. See "as built" at the end for where each build differs from the plan.

## Where Dura is today

- Web Push exists (`app/services/web_push.rb`, no gem) but only bill reminders use it.
- Email carries bill reminders, the Monday weekly email, Dura news and sign-in mail.
- Everything else is live-only: a toast ("Tari added a spend") reaches a partner only if the app is open, and says neither amount nor envelope.
- Things that wait on a person (a loan request, a mukando confirmation, a receipt to check) show as rows on the table. Nobody is told they are there.
- Push is offered in one place, Settings > Notifications. Nothing in the product invites a person to turn it on.

## Rules the design follows

1. **Tell a person about something only if someone else did it, or the calendar did.** Never about their own action.
2. **A lock screen is public.** Push text comes from fixed templates per kind. No amounts unless the person turned them on (the existing bill reminder switch, widened to all kinds). Nothing a person typed (notes, item names, coach text) is ever in a push.
3. **Privacy lines hold.** A private pocket notifies only its owner. A mukando group notifies only its active members. Nobody learns about a household they are not in.
4. **Push is lossy, so the inbox is the record.** Every notification is a row the person can read in the app. Push and email are ways of delivering that row.
5. **Bundle and cap.** Three spends in ten minutes is one notification. Activity pushes have a daily cap. Things that need the person, and security alerts, are never capped.
6. **Check again at send time.** A spend that was undone, a loan someone else already approved, or an item the person already saw in the app sends nothing.
7. **Each person decides, per category and per household.** Defaults are set so that a person who changes nothing gets a useful, quiet stream.

## What to notify

"Push default" is what a person gets if they allow notifications and change nothing. Every row also lands in the inbox.

### 1. Needs you

Stays in the inbox until the thing is done, by anyone. Never capped, never held by quiet hours past 07:00.

| Event | Who is told | Push default | Notes |
|---|---|---|---|
| A piggy loan is requested | Every member who can approve | On | Actions: Approve, Look. Replaces the table-only notice. |
| Your loan request was approved, declined or cancelled | The requester | On | |
| A mukando entry asks you to confirm | That member | On | Today only visible on the table. |
| A mukando entry was disputed | The keeper | On | |
| A turn swap or keeper handover is offered to you | That member | On | |
| A receipt you sent has been read and is ready to check | The sender | On | Only if they left the scan screen. The email reply stays for emailed receipts. |
| A receipt could not be read | The sender | On | |

### 2. Money on the shared table

The partner activity the toast covers today. Bundled per person per household: the first event waits 2 minutes, later ones join it for up to 15.

| Event | Who is told | Push default | Notes |
|---|---|---|---|
| A spend is recorded | Other members | On, bundled | "Tari recorded a spend from Groceries", or "Tari recorded 3 spends". Option: only above an amount the person sets. |
| A spend from an envelope you keep | The envelope's keeper | On | Sent even when "spends" is set to large only. |
| Cash came in and was stuffed | Other members | On | Rare and high value. |
| Money moved between envelopes | Keepers of the envelopes touched | On | Others see it in the inbox only. |
| An IOU was squared up, a debt forgiven or written off | Other members | On | |
| A cash count found a difference | Other members | On | No push when the count matched. |
| An entry you recorded was undone by someone else | The original recorder | On | |
| An envelope ran out, or started borrowing from another | Other members and the keeper | On | Once per envelope per month. |
| A savings goal was reached | Everyone but the person who tipped it | On | 100% only. Earlier milestones and stamps are inbox only. |

### 3. Dates

Sent at the person's chosen time of day in the household's zone, like bill reminders now.

| Event | Who is told | Push default | Notes |
|---|---|---|---|
| A bill is due (existing) | Per the person's scope setting | On | Moves onto the new system unchanged: same three nudges, Paid and Snooze. |
| A bill is due and its envelope is short | Same | On | Replaces the plain reminder for that bill: "Rent is due Friday and the envelope is short". |
| Expected income day | Members | On | "Did the salary arrive?" opens cash-in with the payday split. Sent that evening if not yet marked received. |
| A loan instalment is due, or missed | The repayer; approvers on a miss | On | |
| A mukando contribution is due, or your payout turn is next | That member | On | |
| A debt payment day (debts outside Dura) | Members | Off | Inbox only by default. |

### 4. Shopping lists

| Event | Who is told | Push default | Notes |
|---|---|---|---|
| Items added to a list while someone is shopping it | Whoever ticked an item in the last 2 hours | On | This is the one that matters: the person in the shop. |
| Items added otherwise | Other members | Off | Inbox only. |
| A shop was finished | Other members | Covered by the spend it records | |

### 5. Coach and recaps

| Event | Who is told | Push default | Notes |
|---|---|---|---|
| The weekly check-in is ready (Monday) | Members with AI consent | On | Alongside the email. Push says only that it is ready. |
| A mid-week heads-up | Members with AI consent | On, at most one a week | See "Where a model decides" below. |
| The month or year recap is ready | Members | On | |
| Nothing recorded for 7 days | Members | On | Once, then again at 21 days, then never until they record something. |

### 6. Account and security

Always on. Email as well as push.

| Event | Who is told |
|---|---|
| Sign-in on a new device | The person, on their other devices and by email |
| Password changed, API token created, Visa linked | The person |
| Someone joined your household, was removed, or ownership moved | Owners, and the person affected |
| Account closure requested | The person |

### Deliberately not notified

- Your own actions, on any device.
- Stamps and milestones below 100% (inbox only).
- Note edits, envelope renames, rearranging the table.
- Anything in a pocket, to anyone but its owner.
- Marketing. Dura news stays email only with its own switch.

## Where a model decides

Sums and rules stay in code. Three places hand judgement to a model, in line with the AI-native direction:

1. **The mid-week heads-up.** Code computes the facts (spending pace against days left, envelopes close to empty, income not yet arrived). The model decides whether any of it is worth interrupting someone for, and writes the note. The push itself is a fixed line ("Your coach has a note about Groceries"); the model's words show only inside the app. If the model says nothing is worth it, nothing is sent.
2. **Settings by conversation.** The coach gets a tool to read notification settings and draft changes as a proposal card ("stop telling me about shopping lists", "only tell me about spends over $20"), like the bill reminder timing card today.
3. **Later, "only the unusual ones".** A third choice for spends beside "all" and "above an amount", where the model flags a spend that is out of pattern for that household. Not in the first build.

## How it works

### One entry point

```
Notifications.publish(:spend_recorded, subject: entry, actor: user, household: household)
```

Called from the after-commit points that already exist: `Ledger::Base#after_commit` (next to the broadcaster), `Groceries::Broadcaster`, the loan and mukando services, `Receipts::Notifier`, `Gamification::EvaluateJob`, `WeeklyDigestJob`, and one scheduler for dates. The caller names a kind and a record. It cannot pass text.

### Kinds are declared in one place

Each kind states: category, who is told, the bundle window, urgency and how long a push service may hold it, the deep link, the actions, the two templates (with and without amounts), and a "still true?" check. Adding a notification is adding a kind, not writing a new delivery path.

### Tables

- `notifications`: one row per person per event or bundle. `user_id`, `household_id` or `mukando_group_id`, `kind`, `subject` (polymorphic), `actor_id`, `key` (unique per user, for dedup and bundling), `params` (ids and counts only, no rendered text), `created_at`, `seen_at`, `read_at`, `resolved_at`, `pushed_at`, `opened_at`. Text is rendered when shown, from live records, so a reversed spend or a deleted bill takes its words with it. Rows are deleted after 90 days and with their household.
- `notification_preferences`: `user_id`, `category`, `push`, `email`, `options` (the spend amount, for example). Missing row means the default.
- On `memberships`: `notifications_level` (all, needs me only, none) and `notifications_muted_until`, so a person can quieten one household or group, for good or for an hour.
- On `users`: quiet hours (default 21:00 to 07:00) and `show_amounts_on_lock_screen`, taking its value from today's bill reminder switch.
- `bill_reminders` stays as the claim log for bill nudges. `web_push_subscriptions` gains `last_delivered_at` and `failure_count`.

### Delivery

1. `publish` enqueues a fan-out job. It resolves who is told, drops the actor, checks each person's preferences and the household level, and claims the row by its unique key. A second event inside the bundle window updates the same row's count.
2. A deliver job runs after the bundle window. It checks the event is still true, the person is still a member, and whether they have already seen it.
3. **Already seen in the app.** Each signed-in page listens on a per-person stream. When a notification arrives while the page is visible, the page shows the toast and marks the row seen. The deliver job then skips the push. The 2 minute wait is what makes this work, and it means no silent pushes, which iOS punishes by revoking the subscription.
4. Quiet hours hold activity pushes until morning and merge them into one. The daily cap (8 activity pushes per person) drops the rest to inbox only.
5. Push goes to every device of that person. A device the push service no longer knows is deleted, as now.
6. Email is sent only for security alerts, the existing emails, and a "needs you" item still unseen after 24 hours by a person with no push device.

### In the app

- A bell in the shell with a count of unread "needs you" items, also set as the home screen icon badge.
- `/notifications`: "Needs you" on top, then earlier ones by day. Tapping one opens the thing itself.
- The table's notice rows (loan requests, mukando waiting, receipts to check) stay, and read from the same rows.
- Settings > Notifications becomes six category rows, each with a push switch, plus quiet hours, lock screen amounts, a per-household level, and "This device".
- API: `GET /api/v1/notifications`, mark read, read and update preferences. The CLI follows.

### Asking for permission

Never on page load. Dura asks in the moment a notification would have helped, once each:

- after the first bill is added ("Remind me on this phone");
- when a partner joins ("Tell me when Tari records a spend");
- after sending a loan request ("Tell me when it is answered");
- after emailing or sharing a receipt.

On iPhone the ask first explains that Dura must be added to the home screen, since iOS only allows push for installed apps.

## Patterns borrowed from our other apps

Several of our other products already send push. What each does well, and what Dura takes:

| Pattern | Take for Dura |
|---|---|
| Dedup keys claimed under a per-person advisory lock, a cap, bundling ("Tari and 2 others"), the message built at send time, and a log that stores keys and no text | The claim, cap, bundle and send-time check are the core of this design |
| A fixed set of kinds where callers cannot pass text, per-kind TTL and urgency, only real browser push hosts accepted, endpoint and keys encrypted at rest, and the Declarative Web Push payload that iOS 18.4+ shows without running the service worker | All of it. Before this work Dura accepted any URL as a push endpoint and stored the keys in the clear |
| A native app whose push carries no content at all, with categories that have their own switches, security that cannot be turned off, quiet hours and timed mutes | The category model and timed mutes. A web push cannot be content-free, so Dura's version of the rule is fixed templates and no amounts |
| One entry point with channel adapters (in-app, WhatsApp, email, push, SMS) and fakes outside production | One entry point, channels chosen by preference, per-type switches, quiet hours |
| Push first, then WhatsApp if the push goes unanswered | The pattern for decision 5 |
| An inbox row that drives the list, the badge and the push together | The inbox-first model. Its weakness was sending inside a model callback with free text; Dura uses jobs and templates |

Two more things that changed the plan:

- **Set an explicit VAPID key pair** instead of deriving it from `secret_key_base`, so rotating the app secret does not silently retire every subscription. `VAPID_PRIVATE_KEY` is already read when set; setting it retires today's subscriptions once.
- **Plan for iPhone from the start.** Every app that skipped the "install to home screen first" state had to retrofit it.

## Decisions for Kuda

1. **Spends: all bundled, or large only, by default?** Recommended: all, bundled. It is what partners expect and bundling keeps it to a few a day. The risk is a person muting Dura in their phone's settings, which would also silence bill reminders; the daily cap and the easy "only above an amount" option are the guard.
2. **Mukando push.** The legal ruling (M14) was "no email except the invite". Push was not considered. Recommended: allow "needs you" and due-date pushes with the group's name and no amounts, after Legal reviews it.
3. **Email fallback for "needs you".** The loan notice was built as "no email in v1". Recommended: one email after 24 hours unseen, only for people with no push device.
4. **Open tracking.** Recording that a notification was tapped (first party, no pixels) lets us see which kinds people value. It needs a line in the Privacy Notice.
5. **WhatsApp as a channel.** iPhone users must install Dura before push works, and WhatsApp is universal in Zimbabwe. One of our other apps already escalates an unanswered push to WhatsApp. Recommended: design for it now (the adapter seam), decide after the first phase shows how many people enable push, and if yes, use it only for unanswered "needs you" items.

## Legal and privacy

- The Privacy Notice describes push for bill reminders only. This needs a new version covering the notification log, the wider set of events, quiet hours and tap tracking, with the consent version bumped in the same change.
- The coach heads-up sends the same data the weekly check-in already does. No new data leaves for the model.
- Legal reviews before phase 1 ships.

## Build order

**Phase 1: the foundation and the gap people feel.**
Kinds registry, tables, fan-out and deliver jobs, seen-in-app suppression, the bell and inbox, the new Settings page, permission asks with the iPhone install-first state, endpoint host allowlist, encrypted endpoint and keys, an explicit VAPID key pair, declarative payload. Kinds: bill reminders moved over, spends and cash-ins, envelope you keep, loan requests and answers, receipt ready. Privacy Notice update.

**Phase 2: dates and groups.**
Expected income, bill shortfall, loan instalments, mukando (pending decision 2), shopping lists, envelope ran out, goal reached, security alerts, API and CLI, coach settings tool.

**Phase 3: the coach.**
Weekly check-in and recap pushes, the mid-week heads-up, the lapsed nudge, and the WhatsApp decision.

## Phase 1 as built

Where the build differs from the plan above:

- **Bill reminders share the inbox but keep their own delivery.** `BillReminders::Deliver` still sends the email and the push at the person's own time, with Paid and Snooze. Each nudge also writes or bumps one inbox row per due date, which waits under "Needs you" until the bill is paid or skipped.
- **Bundling is a debounce.** Each event queues a delivery two minutes out, and only the newest one sends, so a bundle goes out once things have been quiet for two minutes. Events within 15 minutes of the first join the same row.
- **The email fallback for "needs you" (decision 3) is not built.** It moves to phase 2.
- **The explicit VAPID key is a deploy step, not code.** The app already reads `VAPID_PRIVATE_KEY` when it is set.
- **The table's notice rows are unchanged.** They still read the loan, mukando and receipt records directly.
- **Settings shows three categories**, the ones with kinds behind them: things that need you, money on the table, and bills.

## Phases 2 and 3 as built

Built 2026-12-22. Where the build differs from the plan above:

- **Three kinds of audience.** A kind belongs to a household, a savings group or one person. Group and person kinds have no household, so the inbox, the bell and the settings page work without one.
- **The bell number means "waiting on you".** Other unread news shows as a dot. This answers the phase 1 review, where a spend and a loan request both counted as 1.
- **Security notices are mandatory.** New sign-in, password changed, API token created, member joined or removed, ownership moved. They have no switch, ignore quiet hours, push even when the page is open, and always email. A linked Visa is told in the app and by push only.
- **New browser detection uses a cookie.** A signed cookie remembers which accounts have signed in on this browser. Accounts younger than ten minutes are not told about their own first sign-in. The Privacy Notice describes the cookie.
- **Savings groups follow Legal's conditions.** Active members only. The push shows the group name and a fixed line, never an amount, a balance, another member's name, a note or the payout order. Each group has its own switch (everything, only what needs me, nothing) on each membership. Groups never email. Share-outs are not announced.
- **The email fallback is one email, after a day.** If something under "needs you" is still unanswered and unread after 24 hours, one email goes out. It has its own switch and a one-click unsubscribe.
- **Dates run hourly.** One scheduler finds the households where it is 08:00 or 18:00 locally. Income expected, loan instalments due and missed, group contributions due and the next payout all hang off it.
- **Shopping lists moved off the partner toast.** Adding items now goes through notifications, bundled, with a switch for "every list" or only the lists you have used.
- **The mid-week heads-up is a model's call.** On Wednesdays the coach is asked whether anything is worth saying. Most weeks it answers NOTHING and nothing is stored or sent. The push itself is a fixed line and names no envelope; the detail is in the app.
- **WhatsApp is not built.** It is a decision, not code. The recommendation is to wait until there is a month of phase 1 and 2 usage to show whether push and email are missing people.
- **Not built from the "what to notify" table:** transfers between households, IOUs squared or forgiven, a cash-count difference, an entry undone by someone else, debt payment day, and "shop finished". None was in the build order.
- **Settings by API, CLI and coach.** `GET/PATCH /api/v1/notification_settings`, `GET /api/v1/notifications`, `dura notifications`, and a coach proposal the person confirms.
- **Privacy Notice 1.8** and consent version `dura-consent-2026-12-22`. Nobody is asked again. The group join and start texts have new versions that name notice 1.8 and say a group can notify; Legal reviewed both on 2026-12-22: 1.8 is not a material change, and older group grants still stand, but a member who agreed to the older text starts at "only what needs me" for that group until she chooses more.

## How we will know it works

- Share of active people with push on at least one device.
- Taps per notification by kind, and the share of each category switched off.
- Time from a loan request or mukando confirmation to its answer, before and after.
- Households recording at least one entry a week, which is the product's first goal.
