# dura: the command line client

`cli/dura` is one Ruby file with no gems (Ruby 3.2+ standard library). It
talks to the [API](api.md) and is made for people and AI agents alike.

## Install

```sh
curl -fsSL https://durafinance.co.zw/cli/dura -o ~/.local/bin/dura
chmod +x ~/.local/bin/dura                    # or anywhere on your PATH
```

The server serves the same file it runs, so installing from it (rather than
from a checkout) is what keeps the client in step with the API. From a
checkout, `install -m 755 cli/dura ~/.local/bin/dura`.

## Update

```sh
dura update --check    # say whether the server has a newer CLI
dura update            # replace this instalment with the served one
```

`dura update` fetches `/cli/dura` from the configured server (no token
needed), refuses to go backwards, and writes the new file beside the old one
before renaming it into place. Re-run it on each machine or agent after a
release; `dura version` prints what you have.

## Log in

Give each machine or agent its own token, made on the Account page
(Settings → your name at the top → Apps and agents):

```sh
dura login --token -        # paste the token on stdin
# or sign in with email and password (prompts for the password)
dura login --email you@example.com
```

`--url` defaults to https://durafinance.co.zw; pass it for a local or other
server. The token and URL are saved to `~/.config/dura/config.json` (mode 600).
Environment variables override the file: `DURA_URL`, `DURA_TOKEN`,
`DURA_HOUSEHOLD`. In more than one household? `dura use "Moyo family"`.
Your private pocket is never picked as the default; use it with
`dura --household Private table` or `dura use Private`.

## Everyday use

```sh
dura table                                        # balances, budgets, IOUs
dura spend groceries 74.99 Peanut butter          # note is the rest of the line
dura spend airtime 12 "Data bundle" --from transport   # paid with Transport's cash: IOU
dura spend groceries 230 --receipt till-slip.jpg --date 2026-10-08
dura spend groceries 230 --receipt front.jpg --receipt back.heic   # several receipt files
dura cash-in 200 --electronic 210 --source payoneer \
  --split groceries=120 --split transport=50 --split piggy=30
dura move groceries school 10 --note "Uniform fund"
dura envelopes add "ZiG transport" --currency ZWG --budget 600   # an envelope of ZiG notes
dura exchange groceries "zig transport" 1 30      # changed $1 for ZiG30 (the rate is 30)
dura exchange groceries "zig transport" 10 --rate 32   # or HANDED and a rate the person gave
dura allowance kuda 25 October --from fun        # pay Kuda; it lands in Kuda's private pocket
dura settle airtime transport --note "October share"   # square up the whole IOU
dura count gas 10 --reason lost                   # count the notes; book the difference
dura entries --envelope groceries --month 2026-10
dura edit 18 --amount 70.50                       # change a spend (new entry id)
dura edit 22 --note "Uniform top-up"              # a move's note (same entry id)
dura undo 22
dura month 2026-09
dura recap 2026-09                               # the month in review: came in, spent, saved, stamps
dura recap --year 2026                          # the whole year
```

Loans from the piggy (another member approves before any cash moves; a loan
is its id or a unique part of its purpose):

```sh
dura loans ask 2000 --months 12 New phone         # personal: lands in your private pocket
dura loans ask 300 --months 3 --joint --into groceries Date night
dura loans ask 2000 --months 12 --rate 10 Phone   # flat interest, only if agreed; default 0
dura loans [--status pending|open|behind|closed|declined|cancelled]
dura loan phone                                   # plan and history
dura loans approve phone --note "Go for it"       # or: decline (--note), cancel (your own request)
dura loans repay phone                            # what's due now; personal loans from your pocket
dura loans repay date 100 --from groceries        # joint loans: from a household envelope
dura cash-in 600 --split groceries=500 --repay date=100
dura loans skip phone
dura loans reschedule phone 6 --start 2026-12-01  # the total never changes
dura loans forgive phone 200 --note Birthday      # anyone but the borrower
```

`dura table` shows what's lent out and which repayments are due.

Savings groups (mukando). A group keeps its own book, apart from your
household. Pick it with `--group ID|NAME` (not needed when you're in one).
Members, places and loans take an id or a unique part of the name. The
keeper records; each member confirms what involves her:

```sh
dura mukando                                      # your groups, the cycle, the pool
dura mukando show                                 # this month, my position, where the money is, the rules
dura mukando position                             # paid in, owed, my month, share-out if it ended today
dura mukando rotation                             # every month's recipient and pot; swaps waiting
dura mukando book [--status pending] [--kind loan_out]
dura mukando entry 41                             # one entry with its confirmations
dura mukando places                               # balances by place; they add up to the pool
dura mukando places add "Rudo — EcoCash" --holder rudo --kind account
dura mukando places archive ecocash
dura mukando loans
dura mukando loan rudo
dura mukando waiting                              # what's waiting for you to confirm
dura mukando confirm 17                           # people only: your own word
dura mukando dispute 17 "I paid $100, not $120"   # people only
```

Keeper only:

```sh
dura mukando record contribution tsitsi --month 1 --into "chipo cash"   # both parts: what's still unrecorded
dura mukando record contribution rudo --month 2 --round 100 --savings 0 --into "chipo cash" --date 2026-12-05
dura mukando record payout --month 1 --from "chipo cash"                # the confirmed pot not yet paid out
dura mukando record loan rudo 60 --from "chipo cash" --check           # the rate lines and warning; nothing saved
dura mukando record loan rudo 60 --from "chipo cash"
dura mukando record repayment rudo 20 --into "chipo cash"
dura mukando record handover 200 --from "chipo cash" --to ecocash      # both holders confirm
dura mukando record write-off rudo --note "Agreed at our meeting"      # the members who bear it must agree
dura mukando reverse 41 --note "Wrong amount"                           # then record it again
dura mukando keeper tsitsi                                              # offer the book; she accepts
dura mukando share-out [finalise]                                       # finalise: from the last day
```

Any member: `dura mukando swap chipo` asks to swap payout months;
`dura mukando swap accept 3` (or `decline`, or `cancel` your own request) and
`dura mukando keeper accept` (or `decline`) answer. Starting a group,
inviting, joining, starting a cycle, leaving and exporting your records are
in the app.

Receipts:

```sh
dura scan slip.jpg --wait                         # upload; wait for the suggestions
dura scan top.jpg middle.jpg bottom.jpg           # a long receipt in parts: pages of one receipt
dura scan a.pdf b.png --separate                  # two different receipts, two scans
dura receipt 12                                   # check the lines
dura confirm 12                                   # accept the suggestions
dura confirm 12 --line "Bread=24.99=groceries" --line "Bus card=5=transport" --from groceries
dura discard 12
```

Receipt files can be JPEG, PNG, WebP, HEIC/HEIF or PDF, up to 15 MB each and
8 pages per receipt. Several files to `dura scan` are pages of one receipt
(one scan, counted once against the daily limit) unless you add `--separate`.

Bills: what the household has committed to pay, with a due date. A bill is a
plan: paying one records a normal spend from its envelope, and nothing moves
before that.

```sh
dura bills                                            # this month: committed, paid, still due
dura bills add Rent 800 --due 2026-12-01 --envelope rent --repeat monthly
dura bills add "School fees" 120 --due 2026-12-05 --envelope school --note "Term 3"
dura bills pay rent                                   # the oldest due date; paying records a spend
dura bills pay rent 200                               # part payment
dura bills skip rent                                  # not this time
dura bills unskip rent
dura bills match rent 41                              # link a spend you already recorded (nothing moves)
dura bills edit rent --amount 850 --due 2027-01-01    # the plan; future due dates follow
dura bills archive rent                               # its history stays
dura bill rent                                        # the plan and every due date
```

Shopping lists: a shared list for the shop. Add, claim ("I'll get this") and
tick from anywhere; everyone's open list updates live. `finish` records one
spend for what's ticked and keeps the rest for next time. Pick the list with
`--list` when you have more than one.

```sh
dura shopping                                         # the list by aisle, estimates, what's left in its envelope
dura shopping lists
dura shopping new "Month-end bulk shop" --envelope groceries
dura shopping add bread --qty 2                       # aisle from the name; estimate from your past receipts
dura shopping add "Cooking oil" --qty "2 L" --estimate 4.50 --list bulk
dura shopping claim bread                             # I'll get this (unclaim: only you)
dura shopping tick bread                              # in the trolley (untick to undo)
dura shopping edit oil --aisle pantry --estimate 5
dura shopping remove matches
dura shopping finish 23.40                            # one spend from the list's envelope
dura shopping finish 23.40 --from transport           # paid with Transport's cash: IOU
dura shopping clear                                   # ticked items off, no spend (already recorded)
dura shopping archive --list bulk
```
Whose a bill is: shared by everyone (the default, equal shares), one member's,
a few members' (equal shares) or custom shares that add up to the amount. A
member is a user id or part of a first name; `me` is you. The odd cent of an
equal split goes to whoever joined first. A payment counts for whoever paid
it, and pays the bill for everyone.

```sh
dura bills add Phone 60 --due 2026-12-20 --envelope airtime --mine
dura bills add Water 45 --due 2026-12-20 --envelope bills --for sam,alex
dura bills add "School fees" 100 --due 2026-12-05 --envelope school --share alex=70 --share sam=30
dura bills edit phone --everyone                      # back to everyone, equal shares
dura bills --member me                                # your bills: your share, what you paid, what's still due
dura bills --member sam                               # someone else's
```

Expected income: money you know is coming. Also a plan: nothing moves until
the cash-in is recorded, and matching a cash-in to a pay date marks it
received. `plan` is the month's figure (a plan, not a balance) and `payday`
suggests how to split cash that just arrived.

```sh
dura income                                           # expected incomes, open pay dates, this month's plan
dura income add Salary 1200 --on 2026-12-25 --source payoneer --repeat monthly
dura income add "Client payment" 300 --on 2026-12-18 --note "Invoice 42"
dura income edit salary --amount 1300 --on 2026-12-24
dura income received 12 --entry 41                     # link the cash-in that arrived (nothing moves)
dura income plan --month 2026-12                      # expected, received, bills still due, left after commitments
dura income payday 200                                # suggested split: bills first, then budgets, rest to piggy
dura income archive salary                            # its history stays
```

Investments: things you pay into over time and keep (a stand, a car, shares).
A payment leaves an envelope; the amount toward it and the extra costs are kept
apart, and Dura adds up what it has cost. An investment is its id or a unique
part of its name; a cost is its name on the household's list (`dura costs`),
and a new name joins the list:

```sh
dura investments                                      # each one: paid, left, costs, what it will have cost
dura investments add "Stand 7001" --price 16618 --monthly 265 --by 2032-12-31 --payee "Rawson Properties" --from "business income"
dura investments add "Unit trust"                     # no price: just counts what goes in
dura investments pay stand 500 --cost "Platform fee=16.80" --cost "Bank charge=8.75"   # $525.55 leaves the usual envelope
dura investments pay stand 265 --from savings --date 2026-12-01 --note "December"
dura investments pay stand --cost "VAT=300"           # a tax or fee on its own
dura investment stand                                 # costs by type, the plan, every payment
dura investments edit stand --price 17000             # or --monthly, --by, --payee, --from, --paid-before, --note, --name
dura investments archive stand                        # and: dura investments reopen stand; dura investments --all
dura costs                                            # the list; dura costs --all includes archived
dura costs add "Transfer duty" --kind tax             # fee (default), tax, interest or other
dura costs rename transfer "Stamp duty"               # and: dura costs archive stamp
dura undo 31                                          # a wrong payment: undo its entry, then pay again
```

What you buy, item by item: every line of a confirmed receipt, every ticked
item of a finished shopping list. Nothing here moves money. An item is its
id or a unique part of its name:

```sh
dura buying                                           # each item: times, usual price, spent (last 90 days)
dura buying --period year --sort often                # month, quarter, year or all; spend, often or name
dura buying due                                       # what is due before the month ends, and what that shop would cost
dura buying cuts                                      # nice-to-haves, cheaper shops, bigger packs, price rises
dura buying item sugar                                # rhythm, price by shop, the last purchases
dura buying nice chocolate                            # or: need, unsure (let Dura guess again)
dura buying merge "white sugar" --into sugar          # the same thing under two names
dura buying items 412 "tomatoes 2.50" onions          # say what spend 412 bought; the rest is shared out
```

Paying off debt: debts you owe outside Dura and a plan to clear them (with
the Dura loans you're paying back). A debt is a record: `pay` only lowers the
recorded balance, unless `--from` names an envelope, which also records a
spend. The plan is an estimate from the figures entered.

```sh
dura debts                                            # the plan: debt-free date, order, payoff month each
dura debts add Visa 1200 --rate 24.5 --minimum 60 --kind credit_card --lender "First Bank"
dura debts add "Aunt Rudo" 300 --minimum 50 --kind family   # 0% is the default rate
dura debts plan --strategy smallest-balance --extra 50     # a what-if; nothing saved
dura debts plan --strategy highest-interest --extra 50 --save   # remembered for the household
dura debts pay visa 60                                # lowers the recorded balance; nothing moves
dura debts pay visa 60 --from groceries               # also records a spend from Groceries
dura debts correct visa 1185 --note "December statement"
dura debts edit visa --rate 22 --minimum 70           # details; the balance is `correct`
dura debts paid-off "aunt rudo"                       # or: dura debts archive visa, dura debts reopen visa
dura debt visa                                        # one debt with its history
```

Notifications: what Dura has told you, and what may reach your phone. These
are your own, across every household and savings group. A line marked `!` is
waiting for you.

```sh
dura notifications                                    # the inbox; --unread for new lines only
dura notifications read                               # mark everything read
dura notifications settings                           # every switch, quiet hours, each household's level
dura notifications off shopping                       # a category off for your phone (it stays in the inbox); or on
dura notifications spends 20                          # only spends of 20 or more; `all` for every spend
dura notifications lists all                          # every shopping list; `shopping` for only while you shop
dura notifications email off                          # no email when something has waited a day
dura notifications quiet 21:00 07:00                  # quiet hours; or quiet on, quiet off
dura notifications amounts on                         # amounts on the lock screen (off by default)
dura notifications level needs_me                     # this household: all, needs_me or none
dura notifications level none --group 3               # one savings group
```

Bill reminders and the calendar feed. Reminders are your own settings (they
follow you across households); the calendar URL is private to one household,
so treat it like a password.

```sh
dura reminders                                        # on/off, how early, time of day, push devices
dura reminders on                                     # or off (email and push together)
dura reminders days 5                                 # the first nudge, 1-14 days before
dura reminders time 07:30                             # read in each household's own time zone
dura reminders bills mine                             # this household: your bills and everyone's (default), or all
dura reminders test                                   # one email and one push now
dura calendar                                         # the private .ics URL
dura calendar amounts on                              # put amounts in the events (off by default)
dura calendar bills mine                              # only your bills (and everyone's); `all` is the default
dura calendar rotate                                  # a new URL; the old one stops working
dura calendar revoke                                  # stop the feed for good
```

Also: `envelopes [--all]`, `envelopes add NAME --budget 40 --color teal`
(`--color` takes one of the ten envelope colours, or a hex that becomes the
nearest one; `--emoji` still works for old scripts, but only the terminal
shows it: the app shows the colour dot),
`envelopes edit REF --budget 45`, `envelopes archive REF`, `envelope REF`,
`envelopes order gas groceries transport airtime` (every envelope, top to
bottom; the order is the same for everyone in the household),
`groups`, `groups add Bills`, `groups rename bills "Monthly bills"`,
`groups delete bills` (its envelopes become ungrouped; none are archived),
`groups order bills kids fun` (every group, top to bottom),
`envelopes edit rent --group bills` / `--no-group`,
`envelopes edit school --goal 500 --goal-name "School fees" --goal-due 2027-01-15`
(one savings goal per envelope, the piggy included; `--no-goal` clears it;
`envelope REF` shows saved of target, still to save, the monthly figure, the
finish month at this pace and, with more than one member, who has put in
what), `move groceries piggy 20 --for rudo` (records Rudo's contribution to a
goal; without `--for` it counts as yours),
`envelopes edit fun --owner sam` / `--owner me` / `--everyone` (who keeps it: a
label and a filter, everyone can still spend from it), `envelopes --owner me`
(or a member, or `everyone`),
`sources`, `sources add NAME`, `members`, `ious`, `tokens`, `tokens revoke ID`,
`whoami`, `logout [--revoke]`, and `dura api METHOD PATH [JSON]` for anything else.
`dura help COMMAND` shows the options.

## Rules

- **Amounts are in your currency**, not cents: `74.99`, `R74.99`, `$74.99`.
  Each envelope holds one currency; an amount is in the currency of the
  envelope it touches. Money changes currency only with `dura exchange`, and
  `dura table` shows each currency on its own line, then a `≈` total.
- **Envelopes and sources** take an id or a unique part of the name
  (`groc`, `airtime`, `piggy`). Partial names need at least 3 letters, and an
  ambiguous name is refused rather than guessed: money comes out of it.
- **Output** is human-readable on a terminal and the raw API JSON
  (`{ data, meta }` or `{ error }`) when piped. Force with `--human` / `--json`.
- **Exit codes**: 0 ok, 1 API or network error, 2 usage error.
- **Retries are safe.** Every write carries an `Idempotency-Key`; the CLI
  retries dropped connections and 502/503/504 with the same key. Pass your own
  with `--idempotency-key KEY` to make a retry across separate runs safe (an
  agent re-running a step, say).

## For AI agents

- Run with `--json` and read `data`. Errors come back on stdout as
  `{ "error": { "code", "message" } }` with exit code 1; tell the person the
  `message`.
- Read `dura --json table` first: it has every envelope id, balance and budget.
- After a write, report the entry `summary` and the new balance from the
  response rather than doing the arithmetic.
- Use a key derived from the source for writes you might repeat, e.g.
  `--idempotency-key "grocery-2026-10-10-peanut-butter"`.
- Currencies: never add amounts of different currencies and never make up a
  rate. Record `dura exchange` with the two amounts (or the rate) the person
  gives you.
- Loans: approving, declining, forgiving and the interest rate are the
  person's decisions; never make them on your own, and never suggest a rate.
  Describe a loan with `money_lent`, `amount_paid_to_borrower` and
  `interest_rate_flat` together, plus `annual_equivalent`.
- Mukando: `confirm`, `dispute`, swap and keeper answers, `record write-off`
  and `share-out finalise` are the person's own decisions. Show what is
  waiting and act only on her answer for that one entry. Record a loan with
  `--check` first and show the person the lines and any `rate_warning` word
  for word.