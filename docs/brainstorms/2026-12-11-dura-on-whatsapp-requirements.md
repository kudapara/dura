---
date: 2026-12-11
topic: dura-on-whatsapp
---

# Dura on WhatsApp

## Summary

Dura gains a WhatsApp channel: a linked member can record a spend in plain words, send a receipt photo, ask the coach a question, and undo the last thing they recorded, all from a chat, with every money change waiting for an explicit yes.
The channel is an adapter over the services that already exist (Ledger::RecordSpend, Receipts::Reader/Confirm, Coach, Ledger::Reverse); it is not a second ledger.
Inbound messages are free; every reply Dura sends is a paid service message, so the design keeps replies terse and puts this behind Plus.
Voice notes come later, after a transcription provider and its consent wording are decided.
No code is built from this doc until Kuda answers the decisions at the end.

---

## 1. Channel

### What the rates are (Meta, effective 1 October 2026)

- Meta charges **per delivered message**, business → user only. User → business messages are free. Rates depend on the template or message category and the recipient's country code.
- Zimbabwe (+263) is on Meta's **"Rest of Africa"** rate card: marketing **$0.0225**, utility **$0.004**, authentication **$0.004**, service **$0.004** per message.
- **Service messages** (free-form text, image, audio replies by us) are charged since 1 October 2026, after **1,000 free service messages per business phone number per month**. Utility templates are also charged inside the window now.
- A **24-hour customer service window (CSW)** opens and resets on each user message. Free-form replies are only allowed inside it. Outside it, Dura can only send an **approved template** (a utility template such as a reminder costs $0.004).
- Inbound voice notes, photos and text are free to receive; the AI cost of reading them is ours.

### Cloud API direct vs a BSP

| Option | Platform cost | Per message | Notes |
|---|---|---|---|
| **WhatsApp Cloud API (Meta) direct** | $0 | Meta rates only | Meta hosts the API; we own the Meta app, webhook and template management. |
| **360dialog** (BSP) | €49 (~$59)/number/month | Meta rates only | Managed API layer, no inbox. Adds ~$59/month before the first message. |
| **Twilio** | $0 | Meta rates **+ $0.005 per message, inbound and outbound** | Roughly doubles our cost at our volumes (our replies are ~$0.004 each). |

**Recommendation: Cloud API direct.** Dura already runs its own Rails app, jobs and webhooks on Coolify, and Muchiround already self-hosts mail and storage; a BSP adds a monthly fee or a per-message markup for a thin wrapper. A BSP is worth it only if Kuda wants faster onboarding or a support contract. Nothing in the Muchiround estate runs WhatsApp today (checked zim-platform and dura), so there is no existing integration to reuse.

### Template approval and business verification

- Templates are submitted to Meta for review and categorized (utility for reminders/summaries, marketing for anything promotional). Approval can take minutes to a day and can be rejected; an edit re-enters review. v1 needs **one utility template** (optional summary/reminder) at most, because every normal reply happens inside the CSW the user opened.
- The **test number** Meta provides can message five numbers without business verification, which is enough for development. Production (real users, higher limits, a reviewed display name) needs the Meta Business Portfolio **verified**: legal name, address, a phone, and documents (company registration, address proof).

### Explicit asks: things only Kuda can do

- **A1.** Create or open the Meta Business Portfolio for Muchiround LLC and complete **business verification** (documents, phone, address), and accept Meta's and WhatsApp's business terms.
- **A2.** Provide a **phone number dedicated to Dura** that is not already active on WhatsApp (or migrate one, which removes it from personal use), and receive its OTP. A +263 number is the most trustworthy for Zimbabwe users; the rate we pay depends on the recipient's number, not ours, so a +1 number is technically possible but reads as foreign.
- **A3.** Approve the display name **"Dura"** under Muchiround LLC (Meta reviews it).
- **A4.** Add a **payment method** (card) to the WhatsApp Business Account and set a spending limit.
- **A5.** Put the Meta **App Secret, access token, verify token and phone number id** into Coolify as environment variables himself, never in chat.
- **A6.** Get Harvey's sign-off on the legal items in section 5, and decide whether POTRAZ needs anything beyond the existing transfer letter.
- **A7.** Decide the pricing questions in section 6.
- **A8.** Give the go to open build cards; this doc is not a build instruction.

---

## 2. Linking a WhatsApp number to a person and a household

A WhatsApp number is a **person**, not a household: a household may have several members, each with their own number, and one number may be shared by a family.

- R1. A new table, `WhatsAppLink`, holds `user_id`, `wa_id` (E.164, unique), `active_household_id`, `verified_at`, `unlinked_at`, `last_inbound_at`. Any NOT NULL FK to `users` is added to `Users::Closure::REFERENCES` in the same PR, so account closure still works.
- R2. Settings → WhatsApp shows a **one-time code** (8 characters, 10 minutes, single use, stored hashed) and a `wa.me` deep link pre-filled with `LINK <code>`. The person sends it from their own number; Dura replies "Linked to <first name>". This is the opt-in Meta asks for, and it is user-initiated, so no template is needed.
- R3. The **household** a message lands in: the link's `active_household_id`, defaulted to the person's only real shared household, or the last one they used on WhatsApp. With several, Dura lists up to five numbered and stores the answer. `SWITCH` changes it. Dura never acts in a household where the person is not a current member, and re-checks membership on every message.
- R4. **Pockets are not served over WhatsApp in v1.** A number can be shared or read over a shoulder, and a pocket is deliberately private; a pocket-only person gets "Your private pocket stays in the Dura app." This can be revisited with a PIN, but not in v1.
- R5. **Unlinking:** Settings → Unlink, or the person replies `STOP` (WhatsApp's own opt-out, which Dura must honour) or `UNLINK`. After that, messages from the number get the unknown-number reply, and no money message is ever sent again. A link with no inbound message for **90 days** is marked stale and must be re-verified before any money data is shown, because numbers get recycled.
- R6. **Unknown numbers** get one generic reply, at most once per 24 hours: "This number isn't linked to Dura. Open Dura → Settings → WhatsApp to link it." It never says whether a household or user exists.
- R7. One person may have one number linked at a time (a new link replaces the old); a household may have several linked members.

---

## 3. v1 scope, smallest useful first

Everything below goes through the existing services. The WhatsApp layer only parses, asks, confirms and formats.

### 3.1 Record a spend from a sentence

- R8. "spent 12 on bread from groceries" → an AI parse (AiGate, coach model, strict JSON schema) returns `{amount, description, envelope, date}`. The parse is stored as a **draft**, not a spend.
- R9. The reply is one message: `Spend $12.00 · Bread · Groceries` plus `Reply YES to record, NO to cancel, or EDIT <change>.` A draft expires after **30 minutes**.
- R10. Only an explicit `YES`, `OK` or `CONFIRM` records it. `NO`, anything ambiguous, or expiry cancels. `EDIT` re-parses and re-drafts. There is exactly one confirm per draft (`lock!` + status transition), so a double YES or a retried webhook records once.
- R11. The recorded spend uses `Ledger::RecordSpend` with the budget and cash envelope both set to the chosen envelope (the default), `note` = the person's words truncated to 80 characters, and `occurred_at` from the message or today. An idempotency key derived from the draft id and the inbound message id is sent.
- R12. If the envelope is missing or ambiguous, Dura asks one question with up to five numbered options. If the amount is missing, it asks for it. It never guesses an envelope silently.
- R13. The confirmation reply is short: `Recorded. Groceries now $48.20.` (or the over-budget warning line). It never includes the whole household's totals.

### 3.2 Receipt photo

- R14. A photo is downloaded from Meta's media endpoint (URL, then the file with the token), size-checked (10 MB cap, image only in v1), and attached to a `ReceiptScan` with a new source `whatsapp`.
- R15. `Receipts::Reader` reads it (this is AI and needs the person's own AI consent, K-5, like a camera upload). Dura replies with the merchant, total and line count, and `Reply YES to record all, or EDIT to change envelopes.`
- R16. `YES` calls `Receipts::Confirm` with the suggested lines; the existing daily limit (40/household/day) and the existing review rules apply. Nothing is recorded before the yes.
- R17. PDFs and documents are rejected in v1 with a short message ("Send a photo of the receipt").

### 3.3 Ask the coach

- R18. A message that is not a spend or receipt is treated as a question and answered through `Coach.chat` with the existing **read-only** tools. No write tools are added. The existing 30/day/user coach limit applies.
- R19. Replies are capped at ~900 characters and never include another member's notes the household AI rules would hide.

### 3.4 Not in v1

Cash-in, moves, settlements, loans, mukando actions or approvals, editing a recorded spend (undo and re-record instead), multiple currencies beyond the household's, and group chats. Approvals that a person must make stay in the app.

### 3.5 Voice notes (later slice)

- Inbound audio is an OGG/Opus note. It is downloaded, transcribed, then deleted. The transcript feeds the same text pipeline.
- Transcription is another AI processor: Deepgram Nova-3 is ~$0.0043/min, ElevenLabs Scribe ~$0.0033/min, OpenAI Whisper ~$0.006/min (checked 2026-12). A 10-second note costs well under $0.001.
- It needs the person's AI consent, a disclosure naming the transcription provider, a 60-second cap, and Harvey's review. Not built until Kuda picks a provider (or decides against it).

---

## 4. Safety

- R20. **Nothing is written without an explicit yes.** Every write is a draft + confirmation; the default on ambiguity, silence or expiry is no. Confirmations from forwarded or quoted messages are ignored.
- R21. **Undo by reply.** `UNDO` shows the last entry this link recorded in the last 24 hours and asks `Reply YES to undo the $12 spend at Groceries.` `YES` runs `Ledger::Reverse`. It can never undo another member's entry or anything older than 24 hours.
- R22. **Rate limits:** per number 20 messages/hour and 100/day; per household 300 replies/day; the existing coach and receipt limits apply on top. Over-limit gets one short "Slow down" reply, then silence.
- R23. **Webhook checks:** the GET verify handshake checks `hub.verify_token`; every POST is checked against `X-Hub-Signature-256` (HMAC-SHA256 of the raw body with the App Secret, constant-time compare) and rejected with 403 otherwise. Inbound message ids (`wamid`) are unique-indexed and retried deliveries are dropped.
- R24. **No pocket data in a shared chat:** pockets are not served at all in v1 (R4), and a confirmation never names another person's pocket or balance.
- R25. **What is stored, and for how long:** inbound and outbound text is encrypted at rest and kept **30 days**, then purged by a job; drafts are kept 7 days; receipt images follow the existing ReceiptScan retention; voice audio is deleted right after transcription. Meta/WhatsApp also processes and retains messages on its side; the Privacy Notice must say so.
- R26. **Logs (E-1):** never log message text, amounts or notes. Log `wamid`, household id, user id, kind, tokens and outcome only. The webhook params and any new free-text parameter are added to `filter_parameter_logging.rb` in the same PR.
- R27. **Kill switch:** `WHATSAPP_ENABLED=0` stops all sends (the webhook still returns 200 so Meta does not retry forever). A per-household disable also exists.

---

## 5. Legal and consent (for Harvey)

These are the questions, not rulings:

- LQ1. **Meta/WhatsApp as a new processor.** The Privacy Notice section 5 and the processor list must name WhatsApp/Meta, what it does (message delivery), and that message content and media pass through it. Does this need a new consent version, or is it a non-material notice update that keeps existing grants via `ACCEPTED_VERSIONS`? Only Legal decides.
- LQ2. **Cross-border transfer.** Messages and media are processed by Meta outside Zimbabwe, which touches CDPA s28/29 and the POTRAZ transfer letter already used for OpenRouter hosts. Does the letter need an addendum?
- LQ3. **AI consent (K-5).** Parsing a sentence, reading a receipt, answering a coach question and transcribing a voice note are all AI. A person without active AI consent gets "AI isn't turned on for you; open Dura to agree", and nothing is sent to a model. Is that the right refusal copy?
- LQ4. **Retention.** Is 30 days for text right, and does the Privacy Notice need an explicit line per channel?
- LQ5. **Voice notes.** A transcription provider is another processor; what disclosure and consent wording is needed?
- LQ6. **Meta's own terms.** WhatsApp requires a privacy policy URL and an opt-in for business-initiated messages; the `LINK` message is the recorded opt-in. Is anything else needed in the Terms?
- LQ7. **Unknown numbers.** Messages from unlinked numbers are still personal data; is the generic reply and 30-day retention enough?
- LQ8. **Shared numbers.** A household phone may be read by several people. Does the Privacy Notice need a line that WhatsApp replies can be seen by anyone holding the phone?

A Harvey card is opened (blocked) with these questions; it stays blocked until Kuda picks a channel and v1 scope.

---

## 6. Cost per household per month

Assumption: a two-person household using WhatsApp as its main entry point.

| Usage | Outbound messages | Meta ($0.004 each) | AI | Total |
|---|---|---|---|---|
| Light: 20 spends, 3 receipts, 10 questions | ~60 | $0.24 | ~$0.05 | **~$0.29** |
| Base: 80 spends, 10 receipts, 30 questions | ~260 | $1.04 | ~$0.13 | **~$1.17** |
| Heavy: 200 spends, 40 receipts, 100 questions | ~600 | $2.40 | ~$0.45 | **~$2.85** |

- The 1,000 free service messages per business number per month are shared by **all** households; at any real size they cover about four households, so they are ignored above.
- AI is the smaller cost: ~$0.008 per receipt, ~$0.001 per coach answer, ~$0.0002 per parsed spend.

**Against `docs/monetization.md`:** Plus is $2.99/month (~$2.60 net after card fees). Base-case WhatsApp eats ~45% of the net; heavy use eats all of it. So:

- R28. WhatsApp is a **Plus feature**, not free.
- R29. Plus includes a cap (recommend **150 outbound messages/household/month**); beyond it, Dura stops replying except to confirm an already-drafted write, and says so once. The cap is logged like AI usage.
- R30. Replies stay terse: one draft, one confirmation, no echo, no small talk. A read-only "ask the balance" mode costs ~$0.15/month and could be free later.

---

## 7. Slice plan for Linus

Each slice is one card, ships behind the flag, and can be reviewed on its own. No card is opened until Kuda answers.

- **S1. Channel foundation.** `WhatsApp::Client` (send text), webhook controller (GET verify, POST signature check, 200 fast, job), `WhatsAppMessage` (wamid unique, direction, kind, encrypted body, metadata), kill switch, request tests with signed fixtures and replay dedupe. No user-visible feature.
- **S2. Linking.** `WhatsAppLink`, Settings card with code and `wa.me` link, `LINK`, household chooser, `SWITCH`, `STOP`/`UNLINK`, unknown-number reply, stale-link rule, closure integration.
- **S3. Spend draft.** `WhatsAppDraft` (encrypted payload, status, expiry), AI parse schema, YES/NO/EDIT handling, `Ledger::RecordSpend`, idempotency, ambiguity questions, confirmation with the envelope balance.
- **S4. Receipt photo.** Media download, `ReceiptScan` source `whatsapp`, Reader, summary reply, YES → `Receipts::Confirm`, size/type limits, AI consent and daily limit.
- **S5. Coach questions.** Intent routing, read-only `Coach.chat`, reply truncation, rate limits.
- **S6. Undo.** `UNDO` draft, 24-hour window, own-entry only, `Ledger::Reverse`.
- **S7. Hardening and release.** Retention purge job, log filtering, metrics, per-household disable, runbook, Privacy Notice wording (with Harvey), release article under /guides.
- **S8. Voice notes (later).** Provider, consent wording, transcription, audio deletion, cost cap. Blocked on Kuda and Harvey.

---

## Decisions Kuda must make

- **D1. Channel:** Cloud API direct (recommended) or a BSP (360dialog €49/month, Twilio +$0.005/message).
- **D2. Pricing:** is WhatsApp Plus-only with a 150-message cap (recommended), free, or metered?
- **D3. Number:** which number, and is it a +263 number?
- **D4. v1 scope:** text spends + receipt photos + coach (recommended), text only first, or include voice notes?
- **D5. Pockets:** refuse over WhatsApp in v1 (recommended) or allow with a PIN?
- **D6. Retention:** 30 days for message text (recommended) or something else?
- **D7. Voice notes:** do them at all, and if so which transcription provider?
- **D8. Unknown numbers:** one generic reply per day (recommended) or silence?
- **D9. Confirmations:** plain text YES/NO or WhatsApp reply buttons (recommended when the client supports them)?

## Outstanding questions

- Should the Dura WhatsApp number ever be shared with another Muchiround product? (Recommend no: one product, one number, one identity.)
- Should the coach answer full money questions over a potentially shared phone, or only balances and simple summaries?
- Does the diaspora sponsor plan ($4.99) include WhatsApp for the family?

## Sources

- `app/services/ledger/record_spend.rb`, `reverse.rb`: the only write paths the channel uses.
- `app/services/receipts/reader.rb`, `confirm.rb`, `app/models/receipt_scan.rb`: the receipt flow and its limits.
- `app/models/coach.rb`, `coach/tools.rb`, `ai_gate.rb`, `consent.rb`: AI consent and read-only tools.
- `app/models/receipts/inbox.rb`, `app/models/membership.rb`: the existing per-member token pattern for linking.
- `app/models/idempotency_key.rb`, `app/controllers/concerns/api/idempotent.rb`: the existing retry-safety pattern.
- `app/services/users/closure.rb`: why new user FKs must be listed.
- `docs/ai-providers.md`, `docs/monetization.md`, `config/legal/privacy.md`.
- Meta, "Pricing on the WhatsApp Business Platform" (developers.facebook.com), updated 2026-12-02: per-message pricing, Zimbabwe "Rest of Africa" rates, 1,000 free service messages, 24-hour CSW.
- Twilio WhatsApp pricing ($0.005/message) and 360dialog pricing (€49/number/month), checked 2026-12-11.
- Transcription prices (Deepgram, ElevenLabs, OpenAI), checked 2026-12-11.
