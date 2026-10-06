# Dura: cost centers and monetization plan

Status: **parked**. Revisit once there are 10 to 20 households actively using Dura.
Written 2026-10-06 from production data and current OpenRouter prices.

## Where we are

When this was written, production had 2 real households, 0 ledger entries and 3 coach replies. There is no usage yet to test pricing against. The first goal is getting households to use the app every week; pricing comes after that.

## Cost centers

| # | Cost | Driver | Measured / estimated | Notes |
|---|------|--------|----------------------|-------|
| 1 | Receipt reading (AI vision) | Receipts scanned | about 3,868 tokens per receipt on `google/gemini-3.5-flash` ($1.50/M in, $9/M out), about **$0.007 to $0.01 per receipt** | Biggest variable cost. Current limit: 40 per household per day, so a heavy user could cost **about $12/month**. `gemini-3.1-flash-lite` costs about $0.0016 per receipt (6x less) but is less accurate. |
| 2 | Coach chat and weekly insights | Questions asked | about 320 tokens per reply on `deepseek/deepseek-v4.1-flash`, **under $0.001 each** | 30 questions a day (the cap) is still under $0.50/month. |
| 3 | Server | Fixed | **$50/month** (confirmed by Kuda, 2026-10-06) | One Coolify server runs the app, Postgres, Garage S3 and Stalwart mail. It is shared with other projects, so Dura's real share is lower. |
| 4 | Storage and email | Receipt photos, outbound and inbound mail | Close to free | Photos are shrunk to 1,600px, about 10 MB per household per month. Self-hosted mail has no per-email cost; the hidden cost is keeping the server's sending reputation clean. |
| 5 | Payment fees (once we charge) | Each payment | Cards: about 3% plus about $0.30 | About **13% of a $2.99 monthly charge**. Annual billing fixes most of that. EcoCash and other Zimbabwe options need a local gateway such as Paynow; Paystack does not cover Zimbabwe. |
| 6 | Support, fraud on free AI features, ops time | People | Not costed | Real, but no dollar figure yet. |

The ledger itself (envelopes, partner sync, stamps) costs almost nothing per household, so it can be free.

## Revenue options, ranked by fit and margin

### 1. Household subscription (freemium): the base

- **Free:** the full envelope ledger, partner sync and stamps.
- **Dura Plus, about $2.99/month or $24/year per household** (not per person):
  - around 100 receipt scans a month;
  - email receipts;
  - more coach questions;
  - weekly insights;
  - export;
  - more than one household.
- **Margin:** a typical household scanning 20 to 40 receipts costs $0.20 to $0.40 a month, which leaves **about 80% after fees**. Even the 100-scan cap costs about $1.

### 2. Diaspora sponsor plan: the best opportunity

- Dura already tracks money sent electronically against cash received, and the exchange cost between them. That is remittances.
- Relatives abroad have card access, are more willing to pay, and want to see how the money they send is used.
- **Offer:** a relative pays **about $4.99/month** to cover Plus for the family, and gets a consent-based view of the family's table and receipts.
- **Guardrail:** it must stay opt-in by the household, with limited visibility. Otherwise it damages trust.

### 3. Link into Muchiround commerce: fits the company strategy

- Receipt data shows where a household's grocery money goes. Let a relative abroad top up the Groceries envelope by buying groceries through zim-platform, delivered by Muchiround logistics.
- Revenue is the commerce margin, and Dura becomes a source of demand for the platform.

### 4. Remittance referrals

- The "Exchange hawk" stamp and the exchange-cost figures already show which households lose most when converting money.
- A disclosed, neutral "cheaper ways to send money" referral pays per signup.
- **Guardrail:** always disclose it, and never sell data.

### 5. Organizations, later

- NGOs running cash-transfer programs, savings clubs, churches and employers need spend reports backed by receipts, and would pay per household.
- Bigger deals with longer sales cycles. Save this for when the product has proof of use.

### Not doing

- **Ads.** Small Zimbabwean ad prices aren't worth losing trust in a money app.
- **Data sales.** Never.

## Cost controls: do these regardless of the pricing decision

1. Cut free receipt scans from 40 a day to **about 5 to 10 a month**. This removes the $12 worst case.
2. Add a **monthly AI spending cap per household**. Tokens are already logged by type (`Coach.log_usage`, kinds `chat` and `receipt`), so this is a small change.
3. Put a **spending limit on the OpenRouter key**.
4. Consider `gemini-3.1-flash-lite` for free-tier scans and keep `gemini-3.5-flash` for Plus. Accuracy needs testing on real receipts before switching.

## Break-even

- Each paying household contributes about **$2.30/month** after AI and payment fees.
- The server costs **$50/month**, so **about 22 paying households cover it** ($50 / $2.30) if Dura carries the whole server.
- That is the worst case. The server is shared with other projects, so Dura's real share, and its break-even, is lower.
- With the free tier capped (cost control 1), free households cost about $0.05 to $0.10 a month each in AI. 1,000 free users is about $50 to $100 a month on top of the server, so the paid share has to grow with them.

## Owners when this is picked up

- **Kuda:** pricing and the diaspora sponsor plan (decision).
- **Meredith:** spec the free/Plus split and the paywall, following `shared/design-quality.md` (honest paywall, no guilt copy).
- **Warren:** pricing model, how the $50 server is split across projects, and payment gateway (Paynow vs card).
- **Linus:** cost controls 1 to 3 above.

## Triggers to revisit

- 10 to 20 households using it every week, or
- OpenRouter spend above $10/month, or
- someone asks to pay.
