SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: check_entry_balanced(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.check_entry_balanced() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
  eid bigint;
  bad record;
BEGIN
  IF TG_OP = 'DELETE' THEN eid := OLD.entry_id; ELSE eid := NEW.entry_id; END IF;
  SELECT currency_code, SUM(amount_cents) AS total INTO bad FROM postings
    WHERE entry_id = eid GROUP BY currency_code HAVING SUM(amount_cents) <> 0 LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'ledger imbalance: % postings for entry % sum to %', bad.currency_code, eid, bad.total
      USING ERRCODE = 'check_violation';
  END IF;
  RETURN NULL;
END;
$$;


--
-- Name: check_envelope_currency_change(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.check_envelope_currency_change() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM postings WHERE household_id = NEW.household_id AND account_type = 'Envelope'
             AND account_id = NEW.id::text AND currency_code <> NEW.currency_code) THEN
    RAISE EXCEPTION 'currency mismatch: envelope % holds postings in another currency than %',
      NEW.id, NEW.currency_code USING ERRCODE = 'check_violation';
  END IF;
  RETURN NULL;
END;
$$;


--
-- Name: check_posting_envelope_currency(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.check_posting_envelope_currency() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
  envelope_currency varchar;
BEGIN
  IF NEW.account_type <> 'Envelope' THEN RETURN NULL; END IF;
  SELECT currency_code INTO envelope_currency FROM envelopes WHERE id = NEW.account_id::bigint;
  IF envelope_currency IS DISTINCT FROM NEW.currency_code THEN
    RAISE EXCEPTION 'currency mismatch: posting % is in % but envelope % holds %',
      NEW.id, NEW.currency_code, NEW.account_id, envelope_currency USING ERRCODE = 'check_violation';
  END IF;
  RETURN NULL;
END;
$$;


--
-- Name: consents_append_only(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.consents_append_only() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  RAISE EXCEPTION 'consents is append-only: add a new row instead of updating %', OLD.id;
END;
$$;


--
-- Name: fill_bill_currency(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fill_bill_currency() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF NEW.currency_code IS NULL THEN
    SELECT currency_code INTO NEW.currency_code FROM envelopes WHERE id = NEW.envelope_id;
  END IF;
  RETURN NEW;
END;
$$;


--
-- Name: fill_cash_in_currency(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fill_cash_in_currency() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF NEW.currency_code IS NULL THEN
    SELECT currency_code INTO NEW.currency_code FROM households WHERE id = NEW.household_id;
  END IF;
  IF NEW.electronic_currency_code IS NULL THEN NEW.electronic_currency_code := NEW.currency_code; END IF;
  RETURN NEW;
END;
$$;


--
-- Name: fill_currency_from_household(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fill_currency_from_household() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF NEW.currency_code IS NULL THEN
    SELECT currency_code INTO NEW.currency_code FROM households WHERE id = NEW.household_id;
  END IF;
  RETURN NEW;
END;
$$;


--
-- Name: fill_expected_income_currency(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fill_expected_income_currency() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF NEW.currency_code IS NULL THEN
    SELECT currency_code INTO NEW.currency_code FROM funding_sources WHERE id = NEW.funding_source_id;
  END IF;
  RETURN NEW;
END;
$$;


--
-- Name: fill_posting_currency(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fill_posting_currency() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF NEW.currency_code IS NULL AND NEW.account_type = 'Envelope' THEN
    SELECT currency_code INTO NEW.currency_code FROM envelopes WHERE id = NEW.account_id::bigint;
  END IF;
  IF NEW.currency_code IS NULL THEN
    SELECT currency_code INTO NEW.currency_code FROM households WHERE id = NEW.household_id;
  END IF;
  RETURN NEW;
END;
$$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: action_mailbox_inbound_emails; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.action_mailbox_inbound_emails (
    id bigint NOT NULL,
    status integer DEFAULT 0 NOT NULL,
    message_id character varying NOT NULL,
    message_checksum character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: action_mailbox_inbound_emails_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.action_mailbox_inbound_emails_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: action_mailbox_inbound_emails_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.action_mailbox_inbound_emails_id_seq OWNED BY public.action_mailbox_inbound_emails.id;


--
-- Name: active_storage_attachments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.active_storage_attachments (
    id bigint NOT NULL,
    name character varying NOT NULL,
    record_type character varying NOT NULL,
    record_id bigint NOT NULL,
    blob_id bigint NOT NULL,
    created_at timestamp(6) without time zone NOT NULL
);


--
-- Name: active_storage_attachments_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.active_storage_attachments_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: active_storage_attachments_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.active_storage_attachments_id_seq OWNED BY public.active_storage_attachments.id;


--
-- Name: active_storage_blobs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.active_storage_blobs (
    id bigint NOT NULL,
    key character varying NOT NULL,
    filename character varying NOT NULL,
    content_type character varying,
    metadata text,
    service_name character varying NOT NULL,
    byte_size bigint NOT NULL,
    checksum character varying,
    created_at timestamp(6) without time zone NOT NULL
);


--
-- Name: active_storage_blobs_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.active_storage_blobs_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: active_storage_blobs_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.active_storage_blobs_id_seq OWNED BY public.active_storage_blobs.id;


--
-- Name: active_storage_variant_records; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.active_storage_variant_records (
    id bigint NOT NULL,
    blob_id bigint NOT NULL,
    variation_digest character varying NOT NULL
);


--
-- Name: active_storage_variant_records_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.active_storage_variant_records_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: active_storage_variant_records_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.active_storage_variant_records_id_seq OWNED BY public.active_storage_variant_records.id;


--
-- Name: allowance_transfers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.allowance_transfers (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    pocket_id bigint NOT NULL,
    recipient_id bigint NOT NULL,
    spend_entry_id bigint NOT NULL,
    cash_in_entry_id bigint NOT NULL,
    created_by_id bigint NOT NULL,
    amount_cents bigint NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT allowance_transfers_distinct_books CHECK ((household_id <> pocket_id)),
    CONSTRAINT allowance_transfers_positive CHECK ((amount_cents > 0))
);


--
-- Name: allowance_transfers_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.allowance_transfers_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: allowance_transfers_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.allowance_transfers_id_seq OWNED BY public.allowance_transfers.id;


--
-- Name: ar_internal_metadata; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ar_internal_metadata (
    key character varying NOT NULL,
    value character varying,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: bill_occurrences; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bill_occurrences (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    bill_id bigint NOT NULL,
    due_on date NOT NULL,
    amount_cents bigint NOT NULL,
    skipped_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT bill_occurrences_amount_positive CHECK ((amount_cents > 0))
);


--
-- Name: bill_occurrences_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.bill_occurrences_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: bill_occurrences_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.bill_occurrences_id_seq OWNED BY public.bill_occurrences.id;


--
-- Name: bill_payments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bill_payments (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    bill_occurrence_id bigint NOT NULL,
    entry_id bigint NOT NULL,
    amount_cents bigint NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT bill_payments_amount_positive CHECK ((amount_cents > 0))
);


--
-- Name: bill_payments_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.bill_payments_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: bill_payments_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.bill_payments_id_seq OWNED BY public.bill_payments.id;


--
-- Name: bill_reminders; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bill_reminders (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    user_id bigint NOT NULL,
    bill_occurrence_id bigint NOT NULL,
    channel character varying NOT NULL,
    kind character varying NOT NULL,
    sent_at timestamp(6) without time zone,
    snoozed_on date,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT bill_reminders_channel CHECK (((channel)::text = ANY ((ARRAY['email'::character varying, 'push'::character varying])::text[]))),
    CONSTRAINT bill_reminders_kind CHECK (((kind)::text = ANY ((ARRAY['early'::character varying, 'one_day'::character varying, 'day'::character varying])::text[])))
);


--
-- Name: bill_reminders_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.bill_reminders_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: bill_reminders_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.bill_reminders_id_seq OWNED BY public.bill_reminders.id;


--
-- Name: bill_shares; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bill_shares (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    bill_id bigint NOT NULL,
    user_id bigint NOT NULL,
    share_cents bigint,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT bill_shares_share_not_negative CHECK (((share_cents IS NULL) OR (share_cents >= 0)))
);


--
-- Name: bill_shares_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.bill_shares_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: bill_shares_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.bill_shares_id_seq OWNED BY public.bill_shares.id;


--
-- Name: bill_suggestion_dismissals; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bill_suggestion_dismissals (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    product_id bigint NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: bill_suggestion_dismissals_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.bill_suggestion_dismissals_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: bill_suggestion_dismissals_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.bill_suggestion_dismissals_id_seq OWNED BY public.bill_suggestion_dismissals.id;


--
-- Name: bills; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bills (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    envelope_id bigint NOT NULL,
    created_by_id bigint NOT NULL,
    name character varying NOT NULL,
    amount_cents bigint NOT NULL,
    due_on date NOT NULL,
    repeat character varying DEFAULT 'none'::character varying NOT NULL,
    note text,
    archived_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    split character varying DEFAULT 'everyone'::character varying NOT NULL,
    currency_code character varying NOT NULL,
    CONSTRAINT bills_amount_positive CHECK ((amount_cents > 0)),
    CONSTRAINT bills_name_length CHECK (((char_length((name)::text) >= 1) AND (char_length((name)::text) <= 60))),
    CONSTRAINT bills_repeat CHECK (((repeat)::text = ANY ((ARRAY['none'::character varying, 'weekly'::character varying, 'monthly'::character varying, 'yearly'::character varying])::text[]))),
    CONSTRAINT bills_split CHECK (((split)::text = ANY ((ARRAY['everyone'::character varying, 'equal'::character varying, 'custom'::character varying])::text[])))
);


--
-- Name: bills_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.bills_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: bills_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.bills_id_seq OWNED BY public.bills.id;


--
-- Name: cash_counts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.cash_counts (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    envelope_id bigint NOT NULL,
    counted_cents bigint NOT NULL,
    expected_cents bigint NOT NULL,
    entry_id bigint,
    counted_by_id bigint NOT NULL,
    reason character varying,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: cash_counts_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.cash_counts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: cash_counts_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.cash_counts_id_seq OWNED BY public.cash_counts.id;


--
-- Name: cash_ins; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.cash_ins (
    id bigint NOT NULL,
    entry_id bigint NOT NULL,
    household_id bigint NOT NULL,
    funding_source_id bigint NOT NULL,
    electronic_cents bigint NOT NULL,
    cash_cents bigint NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    currency_code character varying NOT NULL,
    electronic_currency_code character varying NOT NULL
);


--
-- Name: cash_ins_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.cash_ins_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: cash_ins_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.cash_ins_id_seq OWNED BY public.cash_ins.id;


--
-- Name: charge_types; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.charge_types (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    name character varying NOT NULL,
    category character varying DEFAULT 'fee'::character varying NOT NULL,
    "position" integer DEFAULT 0 NOT NULL,
    archived_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT charge_types_category CHECK (((category)::text = ANY ((ARRAY['fee'::character varying, 'tax'::character varying, 'interest'::character varying, 'other'::character varying])::text[]))),
    CONSTRAINT charge_types_name_length CHECK (((char_length((name)::text) >= 1) AND (char_length((name)::text) <= 40)))
);


--
-- Name: charge_types_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.charge_types_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: charge_types_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.charge_types_id_seq OWNED BY public.charge_types.id;


--
-- Name: coach_messages; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.coach_messages (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    user_id bigint NOT NULL,
    role character varying NOT NULL,
    content text DEFAULT ''::text NOT NULL,
    tokens integer DEFAULT 0 NOT NULL,
    status character varying DEFAULT 'done'::character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    receipt_scan_id bigint,
    blocks jsonb DEFAULT '[]'::jsonb NOT NULL,
    CONSTRAINT coach_messages_role CHECK (((role)::text = ANY ((ARRAY['user'::character varying, 'assistant'::character varying])::text[])))
);


--
-- Name: coach_messages_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.coach_messages_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: coach_messages_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.coach_messages_id_seq OWNED BY public.coach_messages.id;


--
-- Name: coach_proposals; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.coach_proposals (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    user_id bigint NOT NULL,
    coach_message_id bigint NOT NULL,
    status character varying DEFAULT 'pending'::character varying NOT NULL,
    lines text NOT NULL,
    results jsonb DEFAULT '[]'::jsonb NOT NULL,
    error character varying,
    expires_at timestamp(6) without time zone NOT NULL,
    decided_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT coach_proposals_status CHECK (((status)::text = ANY ((ARRAY['pending'::character varying, 'confirmed'::character varying, 'dismissed'::character varying, 'expired'::character varying, 'failed'::character varying])::text[])))
);


--
-- Name: coach_proposals_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.coach_proposals_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: coach_proposals_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.coach_proposals_id_seq OWNED BY public.coach_proposals.id;


--
-- Name: consents; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.consents (
    id bigint NOT NULL,
    user_id bigint NOT NULL,
    kind character varying NOT NULL,
    version character varying NOT NULL,
    granted_at timestamp(6) without time zone,
    withdrawn_at timestamp(6) without time zone,
    ip_address character varying,
    user_agent character varying,
    copy_via character varying,
    created_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT consents_copy_via CHECK (((copy_via IS NULL) OR (((copy_via)::text = ANY ((ARRAY['email'::character varying, 'screen'::character varying])::text[])) AND (granted_at IS NOT NULL)))),
    CONSTRAINT consents_kind CHECK (((kind)::text = ANY ((ARRAY['core'::character varying, 'ai'::character varying])::text[]))),
    CONSTRAINT consents_one_event CHECK (((granted_at IS NULL) <> (withdrawn_at IS NULL)))
);


--
-- Name: consents_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.consents_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: consents_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.consents_id_seq OWNED BY public.consents.id;


--
-- Name: debt_events; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.debt_events (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    debt_id bigint NOT NULL,
    actor_id bigint NOT NULL,
    entry_id bigint,
    kind character varying NOT NULL,
    amount_cents bigint,
    balance_after_cents bigint NOT NULL,
    occurred_on date NOT NULL,
    note text,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT debt_events_kind CHECK (((kind)::text = ANY ((ARRAY['added'::character varying, 'payment'::character varying, 'corrected'::character varying, 'paid_off'::character varying, 'archived'::character varying, 'reopened'::character varying])::text[])))
);


--
-- Name: debt_events_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.debt_events_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: debt_events_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.debt_events_id_seq OWNED BY public.debt_events.id;


--
-- Name: debt_plans; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.debt_plans (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    strategy character varying DEFAULT 'highest_interest'::character varying NOT NULL,
    extra_cents bigint DEFAULT 0 NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT debt_plans_extra_not_negative CHECK ((extra_cents >= 0)),
    CONSTRAINT debt_plans_strategy CHECK (((strategy)::text = ANY ((ARRAY['highest_interest'::character varying, 'smallest_balance'::character varying])::text[])))
);


--
-- Name: debt_plans_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.debt_plans_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: debt_plans_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.debt_plans_id_seq OWNED BY public.debt_plans.id;


--
-- Name: debts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.debts (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    created_by_id bigint NOT NULL,
    name character varying NOT NULL,
    kind character varying DEFAULT 'other'::character varying NOT NULL,
    lender character varying,
    balance_cents bigint NOT NULL,
    rate_bps integer DEFAULT 0 NOT NULL,
    minimum_payment_cents bigint DEFAULT 0 NOT NULL,
    due_day integer,
    note text,
    status character varying DEFAULT 'active'::character varying NOT NULL,
    closed_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT debts_balance_not_negative CHECK ((balance_cents >= 0)),
    CONSTRAINT debts_due_day_range CHECK (((due_day IS NULL) OR ((due_day >= 1) AND (due_day <= 31)))),
    CONSTRAINT debts_kind CHECK (((kind)::text = ANY ((ARRAY['credit_card'::character varying, 'store_account'::character varying, 'bank_loan'::character varying, 'family'::character varying, 'other'::character varying])::text[]))),
    CONSTRAINT debts_minimum_not_negative CHECK ((minimum_payment_cents >= 0)),
    CONSTRAINT debts_name_length CHECK (((char_length((name)::text) >= 1) AND (char_length((name)::text) <= 60))),
    CONSTRAINT debts_rate_range CHECK (((rate_bps >= 0) AND (rate_bps <= 100000))),
    CONSTRAINT debts_status CHECK (((status)::text = ANY ((ARRAY['active'::character varying, 'paid_off'::character varying, 'archived'::character varying])::text[])))
);


--
-- Name: debts_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.debts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: debts_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.debts_id_seq OWNED BY public.debts.id;


--
-- Name: entries; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.entries (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    kind character varying NOT NULL,
    occurred_at timestamp(6) without time zone NOT NULL,
    created_by_id bigint NOT NULL,
    note text,
    reversed_entry_id bigint,
    voided_at timestamp(6) without time zone,
    receipt_extraction jsonb,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    attributed_to_id bigint,
    CONSTRAINT entries_kind CHECK (((kind)::text = ANY ((ARRAY['cash_in'::character varying, 'spend'::character varying, 'move'::character varying, 'settle'::character varying, 'adjustment'::character varying, 'loan'::character varying, 'write_off'::character varying, 'exchange'::character varying, 'investment'::character varying])::text[])))
);


--
-- Name: entries_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.entries_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: entries_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.entries_id_seq OWNED BY public.entries.id;


--
-- Name: entry_note_edits; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.entry_note_edits (
    id bigint NOT NULL,
    entry_id bigint NOT NULL,
    household_id bigint NOT NULL,
    user_id bigint NOT NULL,
    previous_note text,
    created_at timestamp(6) without time zone NOT NULL
);


--
-- Name: entry_note_edits_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.entry_note_edits_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: entry_note_edits_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.entry_note_edits_id_seq OWNED BY public.entry_note_edits.id;


--
-- Name: envelope_groups; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.envelope_groups (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    name character varying NOT NULL,
    "position" integer DEFAULT 0 NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT envelope_groups_name_length CHECK (((char_length((name)::text) >= 1) AND (char_length((name)::text) <= 30)))
);


--
-- Name: envelope_groups_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.envelope_groups_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: envelope_groups_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.envelope_groups_id_seq OWNED BY public.envelope_groups.id;


--
-- Name: envelopes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.envelopes (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    name character varying NOT NULL,
    emoji character varying DEFAULT ''::character varying NOT NULL,
    color character varying DEFAULT 'slate'::character varying NOT NULL,
    kind character varying DEFAULT 'envelope'::character varying NOT NULL,
    monthly_budget_cents bigint DEFAULT 0 NOT NULL,
    goal_cents bigint DEFAULT 0 NOT NULL,
    goal_name character varying,
    "position" integer DEFAULT 0 NOT NULL,
    archived_at timestamp(6) without time zone,
    balance_cents bigint DEFAULT 0 NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    envelope_group_id bigint,
    goal_due_on date,
    goal_set_on date,
    owner_id bigint,
    currency_code character varying NOT NULL,
    CONSTRAINT envelopes_color_key CHECK (((color)::text = ANY ((ARRAY['amber'::character varying, 'blue'::character varying, 'rose'::character varying, 'teal'::character varying, 'plum'::character varying, 'green'::character varying, 'clay'::character varying, 'olive'::character varying, 'slate'::character varying, 'ink'::character varying])::text[]))),
    CONSTRAINT envelopes_kind CHECK (((kind)::text = ANY ((ARRAY['envelope'::character varying, 'piggy'::character varying])::text[]))),
    CONSTRAINT envelopes_non_negative_targets CHECK (((monthly_budget_cents >= 0) AND (goal_cents >= 0)))
);


--
-- Name: envelopes_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.envelopes_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: envelopes_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.envelopes_id_seq OWNED BY public.envelopes.id;


--
-- Name: exchanges; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.exchanges (
    id bigint NOT NULL,
    entry_id bigint NOT NULL,
    household_id bigint NOT NULL,
    from_envelope_id bigint NOT NULL,
    to_envelope_id bigint NOT NULL,
    from_cents bigint NOT NULL,
    to_cents bigint NOT NULL,
    from_currency_code character varying NOT NULL,
    to_currency_code character varying NOT NULL,
    fee_cents bigint DEFAULT 0 NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT exchanges_amounts CHECK (((from_cents > 0) AND (to_cents > 0) AND (fee_cents >= 0))),
    CONSTRAINT exchanges_two_currencies CHECK (((from_currency_code)::text <> (to_currency_code)::text)),
    CONSTRAINT exchanges_two_envelopes CHECK ((from_envelope_id <> to_envelope_id))
);


--
-- Name: exchanges_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.exchanges_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: exchanges_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.exchanges_id_seq OWNED BY public.exchanges.id;


--
-- Name: expected_income_occurrences; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.expected_income_occurrences (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    expected_income_id bigint NOT NULL,
    received_entry_id bigint,
    expected_on date NOT NULL,
    amount_cents bigint NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT expected_income_occurrences_amount_positive CHECK ((amount_cents > 0))
);


--
-- Name: expected_income_occurrences_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.expected_income_occurrences_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: expected_income_occurrences_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.expected_income_occurrences_id_seq OWNED BY public.expected_income_occurrences.id;


--
-- Name: expected_incomes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.expected_incomes (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    funding_source_id bigint NOT NULL,
    created_by_id bigint NOT NULL,
    name character varying NOT NULL,
    amount_cents bigint NOT NULL,
    expected_on date NOT NULL,
    repeat character varying DEFAULT 'none'::character varying NOT NULL,
    note text,
    archived_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    currency_code character varying NOT NULL,
    CONSTRAINT expected_incomes_amount_positive CHECK ((amount_cents > 0)),
    CONSTRAINT expected_incomes_name_length CHECK (((char_length((name)::text) >= 1) AND (char_length((name)::text) <= 60))),
    CONSTRAINT expected_incomes_repeat CHECK (((repeat)::text = ANY ((ARRAY['none'::character varying, 'weekly'::character varying, 'monthly'::character varying, 'yearly'::character varying])::text[])))
);


--
-- Name: expected_incomes_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.expected_incomes_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: expected_incomes_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.expected_incomes_id_seq OWNED BY public.expected_incomes.id;


--
-- Name: funding_sources; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.funding_sources (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    name character varying NOT NULL,
    archived_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    currency_code character varying NOT NULL
);


--
-- Name: funding_sources_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.funding_sources_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: funding_sources_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.funding_sources_id_seq OWNED BY public.funding_sources.id;


--
-- Name: grocery_items; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.grocery_items (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    grocery_list_id bigint NOT NULL,
    name character varying NOT NULL,
    quantity character varying,
    aisle character varying DEFAULT 'other'::character varying NOT NULL,
    estimate_cents bigint,
    estimate_source character varying,
    added_by_id bigint NOT NULL,
    claimed_by_id bigint,
    claimed_at timestamp(6) without time zone,
    ticked_by_id bigint,
    ticked_at timestamp(6) without time zone,
    receipt_scan_id bigint,
    done_at timestamp(6) without time zone,
    entry_id bigint,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT grocery_items_aisle CHECK (((aisle)::text = ANY ((ARRAY['produce'::character varying, 'dairy'::character varying, 'meat'::character varying, 'pantry'::character varying, 'household'::character varying, 'care'::character varying, 'other'::character varying])::text[]))),
    CONSTRAINT grocery_items_claimed_pair CHECK (((claimed_at IS NULL) = (claimed_by_id IS NULL))),
    CONSTRAINT grocery_items_estimate_not_negative CHECK (((estimate_cents IS NULL) OR (estimate_cents >= 0))),
    CONSTRAINT grocery_items_estimate_source CHECK (((estimate_source IS NULL) OR ((estimate_source)::text = ANY ((ARRAY['history'::character varying, 'member'::character varying])::text[])))),
    CONSTRAINT grocery_items_name_length CHECK (((char_length((name)::text) >= 1) AND (char_length((name)::text) <= 80))),
    CONSTRAINT grocery_items_quantity_length CHECK (((quantity IS NULL) OR (char_length((quantity)::text) <= 40))),
    CONSTRAINT grocery_items_ticked_pair CHECK (((ticked_at IS NULL) = (ticked_by_id IS NULL)))
);


--
-- Name: grocery_items_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.grocery_items_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: grocery_items_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.grocery_items_id_seq OWNED BY public.grocery_items.id;


--
-- Name: grocery_lists; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.grocery_lists (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    envelope_id bigint,
    created_by_id bigint NOT NULL,
    name character varying NOT NULL,
    archived_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT grocery_lists_name_length CHECK (((char_length((name)::text) >= 1) AND (char_length((name)::text) <= 60)))
);


--
-- Name: grocery_lists_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.grocery_lists_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: grocery_lists_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.grocery_lists_id_seq OWNED BY public.grocery_lists.id;


--
-- Name: households; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.households (
    id bigint NOT NULL,
    name character varying NOT NULL,
    currency_code character varying DEFAULT 'USD'::character varying NOT NULL,
    currency_symbol character varying DEFAULT '$'::character varying NOT NULL,
    time_zone character varying DEFAULT 'Africa/Harare'::character varying NOT NULL,
    month_start_day integer DEFAULT 1 NOT NULL,
    demo boolean DEFAULT false NOT NULL,
    join_code character varying,
    join_code_expires_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    pocket_owner_id bigint,
    CONSTRAINT households_month_start_day_range CHECK (((month_start_day >= 1) AND (month_start_day <= 28)))
);


--
-- Name: households_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.households_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: households_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.households_id_seq OWNED BY public.households.id;


--
-- Name: idempotency_keys; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.idempotency_keys (
    id bigint NOT NULL,
    user_id bigint NOT NULL,
    key character varying NOT NULL,
    fingerprint character varying NOT NULL,
    response_status integer,
    response_body text,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    household_id bigint
);


--
-- Name: idempotency_keys_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.idempotency_keys_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: idempotency_keys_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.idempotency_keys_id_seq OWNED BY public.idempotency_keys.id;


--
-- Name: insights; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.insights (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    period_start date NOT NULL,
    content text NOT NULL,
    generated_at timestamp(6) without time zone NOT NULL,
    dismissed_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    kind character varying DEFAULT 'weekly'::character varying NOT NULL,
    CONSTRAINT insights_kind CHECK (((kind)::text = ANY ((ARRAY['weekly'::character varying, 'heads_up'::character varying])::text[])))
);


--
-- Name: insights_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.insights_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: insights_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.insights_id_seq OWNED BY public.insights.id;


--
-- Name: investment_charges; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.investment_charges (
    id bigint NOT NULL,
    investment_payment_id bigint NOT NULL,
    household_id bigint NOT NULL,
    charge_type_id bigint NOT NULL,
    amount_cents bigint NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT investment_charges_amount CHECK ((amount_cents > 0))
);


--
-- Name: investment_charges_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.investment_charges_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: investment_charges_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.investment_charges_id_seq OWNED BY public.investment_charges.id;


--
-- Name: investment_payments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.investment_payments (
    id bigint NOT NULL,
    entry_id bigint NOT NULL,
    household_id bigint NOT NULL,
    investment_id bigint NOT NULL,
    envelope_id bigint NOT NULL,
    principal_cents bigint DEFAULT 0 NOT NULL,
    charges_cents bigint DEFAULT 0 NOT NULL,
    currency_code character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT investment_payments_amounts CHECK (((principal_cents >= 0) AND (charges_cents >= 0) AND ((principal_cents + charges_cents) > 0)))
);


--
-- Name: investment_payments_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.investment_payments_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: investment_payments_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.investment_payments_id_seq OWNED BY public.investment_payments.id;


--
-- Name: investments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.investments (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    created_by_id bigint NOT NULL,
    envelope_id bigint,
    name character varying NOT NULL,
    payee character varying,
    currency_code character varying NOT NULL,
    price_cents bigint DEFAULT 0 NOT NULL,
    monthly_payment_cents bigint DEFAULT 0 NOT NULL,
    paid_before_cents bigint DEFAULT 0 NOT NULL,
    target_on date,
    note text,
    status character varying DEFAULT 'active'::character varying NOT NULL,
    closed_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT investments_amounts CHECK (((price_cents >= 0) AND (monthly_payment_cents >= 0) AND (paid_before_cents >= 0))),
    CONSTRAINT investments_name_length CHECK (((char_length((name)::text) >= 1) AND (char_length((name)::text) <= 60))),
    CONSTRAINT investments_status CHECK (((status)::text = ANY ((ARRAY['active'::character varying, 'archived'::character varying])::text[])))
);


--
-- Name: investments_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.investments_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: investments_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.investments_id_seq OWNED BY public.investments.id;


--
-- Name: invitations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.invitations (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    email character varying NOT NULL,
    token character varying NOT NULL,
    expires_at timestamp(6) without time zone NOT NULL,
    accepted_at timestamp(6) without time zone,
    invited_by_id bigint NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: invitations_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.invitations_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: invitations_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.invitations_id_seq OWNED BY public.invitations.id;


--
-- Name: loan_events; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.loan_events (
    id bigint NOT NULL,
    loan_id bigint NOT NULL,
    household_id bigint NOT NULL,
    kind character varying NOT NULL,
    actor_id bigint NOT NULL,
    amount_cents bigint,
    note text,
    entry_id bigint,
    pocket_entry_id bigint,
    details jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT loan_events_kind CHECK (((kind)::text = ANY ((ARRAY['requested'::character varying, 'approved'::character varying, 'declined'::character varying, 'cancelled'::character varying, 'disbursed'::character varying, 'disbursement_undone'::character varying, 'repaid'::character varying, 'repayment_undone'::character varying, 'skipped'::character varying, 'rescheduled'::character varying, 'forgiven'::character varying, 'closed'::character varying, 'reopened'::character varying])::text[])))
);


--
-- Name: loan_events_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.loan_events_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: loan_events_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.loan_events_id_seq OWNED BY public.loan_events.id;


--
-- Name: loan_instalments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.loan_instalments (
    id bigint NOT NULL,
    loan_id bigint NOT NULL,
    household_id bigint NOT NULL,
    "position" integer NOT NULL,
    due_on date NOT NULL,
    amount_cents bigint NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT loan_instalments_positive CHECK ((amount_cents > 0))
);


--
-- Name: loan_instalments_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.loan_instalments_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: loan_instalments_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.loan_instalments_id_seq OWNED BY public.loan_instalments.id;


--
-- Name: loans; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.loans (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    kind character varying NOT NULL,
    status character varying DEFAULT 'pending'::character varying NOT NULL,
    requested_by_id bigint NOT NULL,
    borrower_id bigint,
    destination_envelope_id bigint,
    pocket_id bigint,
    principal_cents bigint NOT NULL,
    rate_bps integer DEFAULT 0 NOT NULL,
    interest_cents bigint DEFAULT 0 NOT NULL,
    total_cents bigint NOT NULL,
    months integer NOT NULL,
    start_on date NOT NULL,
    purpose text,
    decided_by_id bigint,
    decided_at timestamp(6) without time zone,
    decision_note text,
    disbursed_at timestamp(6) without time zone,
    closed_at timestamp(6) without time zone,
    cancelled_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT loans_interest_capped CHECK ((((rate_bps >= 0) AND (rate_bps <= 10000)) AND ((interest_cents >= 0) AND (interest_cents <= principal_cents)))),
    CONSTRAINT loans_joint_has_envelope CHECK ((((kind)::text = 'personal'::text) OR (destination_envelope_id IS NOT NULL))),
    CONSTRAINT loans_kind CHECK (((kind)::text = ANY ((ARRAY['personal'::character varying, 'joint'::character varying])::text[]))),
    CONSTRAINT loans_months_range CHECK (((months >= 1) AND (months <= 60))),
    CONSTRAINT loans_personal_has_borrower CHECK ((((kind)::text = 'personal'::text) = (borrower_id IS NOT NULL))),
    CONSTRAINT loans_principal_positive CHECK ((principal_cents > 0)),
    CONSTRAINT loans_status CHECK (((status)::text = ANY ((ARRAY['pending'::character varying, 'declined'::character varying, 'cancelled'::character varying, 'open'::character varying, 'closed'::character varying])::text[]))),
    CONSTRAINT loans_total_fixed CHECK ((total_cents = (principal_cents + interest_cents)))
);


--
-- Name: loans_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.loans_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: loans_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.loans_id_seq OWNED BY public.loans.id;


--
-- Name: memberships; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.memberships (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    user_id bigint NOT NULL,
    role character varying DEFAULT 'member'::character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    receipt_email_token character varying,
    ai_notice_seen_at timestamp(6) without time zone,
    loan_notice_seen_at timestamp(6) without time zone,
    calendar_feed_token character varying,
    calendar_feed_revoked_at timestamp(6) without time zone,
    calendar_show_amounts boolean DEFAULT false NOT NULL,
    member_filter character varying DEFAULT 'all'::character varying NOT NULL,
    bill_reminder_scope character varying DEFAULT 'mine'::character varying NOT NULL,
    calendar_scope character varying DEFAULT 'all'::character varying NOT NULL,
    notifications_level character varying DEFAULT 'all'::character varying NOT NULL,
    notifications_muted_until timestamp(6) without time zone,
    CONSTRAINT memberships_bill_reminder_scope CHECK (((bill_reminder_scope)::text = ANY ((ARRAY['mine'::character varying, 'all'::character varying])::text[]))),
    CONSTRAINT memberships_calendar_scope CHECK (((calendar_scope)::text = ANY ((ARRAY['mine'::character varying, 'all'::character varying])::text[]))),
    CONSTRAINT memberships_notifications_level CHECK (((notifications_level)::text = ANY ((ARRAY['all'::character varying, 'needs_me'::character varying, 'none'::character varying])::text[]))),
    CONSTRAINT memberships_role CHECK (((role)::text = ANY ((ARRAY['owner'::character varying, 'member'::character varying])::text[])))
);


--
-- Name: memberships_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.memberships_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: memberships_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.memberships_id_seq OWNED BY public.memberships.id;


--
-- Name: mukando_confirmations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mukando_confirmations (
    id bigint NOT NULL,
    entry_id bigint NOT NULL,
    member_id bigint NOT NULL,
    state character varying DEFAULT 'pending'::character varying NOT NULL,
    note text,
    decided_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT mukando_confirmations_state CHECK (((state)::text = ANY ((ARRAY['pending'::character varying, 'confirmed'::character varying, 'disputed'::character varying])::text[])))
);


--
-- Name: mukando_confirmations_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.mukando_confirmations_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: mukando_confirmations_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.mukando_confirmations_id_seq OWNED BY public.mukando_confirmations.id;


--
-- Name: mukando_cycles; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mukando_cycles (
    id bigint NOT NULL,
    group_id bigint NOT NULL,
    number integer NOT NULL,
    round_cents bigint NOT NULL,
    savings_cents bigint NOT NULL,
    loan_charge_bps integer DEFAULT 0 NOT NULL,
    starts_on date NOT NULL,
    months integer NOT NULL,
    status character varying DEFAULT 'open'::character varying NOT NULL,
    loan_charge_acknowledged_at timestamp(6) without time zone,
    loan_charge_acknowledged_version character varying,
    started_by_member_id bigint NOT NULL,
    closed_at timestamp(6) without time zone,
    closed_by_member_id bigint,
    share_out jsonb,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT mukando_cycles_amounts CHECK (((round_cents > 0) AND (savings_cents >= 0))),
    CONSTRAINT mukando_cycles_charge_acknowledged CHECK (((loan_charge_bps = 0) OR ((loan_charge_acknowledged_at IS NOT NULL) AND (loan_charge_acknowledged_version IS NOT NULL)))),
    CONSTRAINT mukando_cycles_charge_capped CHECK (((loan_charge_bps >= 0) AND (loan_charge_bps <= 10000))),
    CONSTRAINT mukando_cycles_months CHECK (((months >= 2) AND (months <= 30))),
    CONSTRAINT mukando_cycles_status CHECK (((status)::text = ANY ((ARRAY['open'::character varying, 'closed'::character varying])::text[])))
);


--
-- Name: mukando_cycles_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.mukando_cycles_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: mukando_cycles_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.mukando_cycles_id_seq OWNED BY public.mukando_cycles.id;


--
-- Name: mukando_entries; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mukando_entries (
    id bigint NOT NULL,
    group_id bigint NOT NULL,
    cycle_id bigint NOT NULL,
    kind character varying NOT NULL,
    status character varying DEFAULT 'pending'::character varying NOT NULL,
    amount_cents bigint NOT NULL,
    round_cents bigint DEFAULT 0 NOT NULL,
    savings_cents bigint DEFAULT 0 NOT NULL,
    member_id bigint,
    month_index integer,
    from_location_id bigint,
    to_location_id bigint,
    loan_id bigint,
    recorded_by_member_id bigint NOT NULL,
    reverses_id bigint,
    occurred_on date NOT NULL,
    note text,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT mukando_entries_contribution_split CHECK ((((kind)::text <> 'contribution'::text) OR ((round_cents >= 0) AND (savings_cents >= 0) AND ((round_cents + savings_cents) = amount_cents)))),
    CONSTRAINT mukando_entries_kind CHECK (((kind)::text = ANY ((ARRAY['contribution'::character varying, 'payout'::character varying, 'loan_out'::character varying, 'loan_repayment'::character varying, 'handover'::character varying, 'share_out'::character varying, 'reversal'::character varying, 'write_off'::character varying])::text[]))),
    CONSTRAINT mukando_entries_locations CHECK (((((kind)::text = ANY ((ARRAY['contribution'::character varying, 'loan_repayment'::character varying])::text[])) AND (to_location_id IS NOT NULL) AND (from_location_id IS NULL)) OR (((kind)::text = ANY ((ARRAY['payout'::character varying, 'loan_out'::character varying, 'share_out'::character varying])::text[])) AND (from_location_id IS NOT NULL) AND (to_location_id IS NULL)) OR (((kind)::text = 'handover'::text) AND (from_location_id IS NOT NULL) AND (to_location_id IS NOT NULL) AND (from_location_id <> to_location_id)) OR (((kind)::text = 'reversal'::text) AND (from_location_id IS NULL) AND (to_location_id IS NULL) AND (reverses_id IS NOT NULL)) OR (((kind)::text = 'write_off'::text) AND (from_location_id IS NULL) AND (to_location_id IS NULL) AND (reverses_id IS NULL) AND (member_id IS NOT NULL)))),
    CONSTRAINT mukando_entries_positive CHECK ((amount_cents > 0)),
    CONSTRAINT mukando_entries_status CHECK (((status)::text = ANY ((ARRAY['pending'::character varying, 'confirmed'::character varying, 'disputed'::character varying, 'reversed'::character varying])::text[])))
);


--
-- Name: mukando_entries_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.mukando_entries_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: mukando_entries_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.mukando_entries_id_seq OWNED BY public.mukando_entries.id;


--
-- Name: mukando_groups; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mukando_groups (
    id bigint NOT NULL,
    name character varying NOT NULL,
    currency_code character varying DEFAULT 'USD'::character varying NOT NULL,
    currency_symbol character varying DEFAULT '$'::character varying NOT NULL,
    time_zone character varying DEFAULT 'Africa/Harare'::character varying NOT NULL,
    contribution_day integer NOT NULL,
    keeper_member_id bigint,
    keeper_offer_member_id bigint,
    keeper_offered_at timestamp(6) without time zone,
    closed_circle_confirmed_at timestamp(6) without time zone NOT NULL,
    closed_circle_version character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT mukando_groups_contribution_day CHECK (((contribution_day >= 1) AND (contribution_day <= 28)))
);


--
-- Name: mukando_groups_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.mukando_groups_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: mukando_groups_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.mukando_groups_id_seq OWNED BY public.mukando_groups.id;


--
-- Name: mukando_invites; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mukando_invites (
    id bigint NOT NULL,
    group_id bigint NOT NULL,
    email character varying NOT NULL,
    token character varying NOT NULL,
    invited_by_member_id bigint NOT NULL,
    expires_at timestamp(6) without time zone NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: mukando_invites_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.mukando_invites_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: mukando_invites_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.mukando_invites_id_seq OWNED BY public.mukando_invites.id;


--
-- Name: mukando_loans; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mukando_loans (
    id bigint NOT NULL,
    group_id bigint NOT NULL,
    cycle_id bigint NOT NULL,
    borrower_member_id bigint NOT NULL,
    principal_cents bigint NOT NULL,
    charge_bps integer NOT NULL,
    charge_cents bigint NOT NULL,
    total_cents bigint NOT NULL,
    lent_on date NOT NULL,
    due_on date NOT NULL,
    settled_from_share_cents bigint DEFAULT 0 NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT mukando_loans_charge_capped CHECK ((((charge_bps >= 0) AND (charge_bps <= 10000)) AND ((charge_cents >= 0) AND (charge_cents <= principal_cents)))),
    CONSTRAINT mukando_loans_principal_positive CHECK ((principal_cents > 0)),
    CONSTRAINT mukando_loans_settled_range CHECK (((settled_from_share_cents >= 0) AND (settled_from_share_cents <= total_cents))),
    CONSTRAINT mukando_loans_total_fixed CHECK ((total_cents = (principal_cents + charge_cents)))
);


--
-- Name: mukando_loans_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.mukando_loans_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: mukando_loans_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.mukando_loans_id_seq OWNED BY public.mukando_loans.id;


--
-- Name: mukando_locations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mukando_locations (
    id bigint NOT NULL,
    group_id bigint NOT NULL,
    holder_member_id bigint NOT NULL,
    kind character varying NOT NULL,
    label character varying NOT NULL,
    archived_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT mukando_locations_kind CHECK (((kind)::text = ANY ((ARRAY['cash'::character varying, 'account'::character varying])::text[])))
);


--
-- Name: mukando_locations_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.mukando_locations_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: mukando_locations_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.mukando_locations_id_seq OWNED BY public.mukando_locations.id;


--
-- Name: mukando_members; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mukando_members (
    id bigint NOT NULL,
    group_id bigint NOT NULL,
    user_id bigint,
    "position" integer NOT NULL,
    consent_version character varying NOT NULL,
    consented_at timestamp(6) without time zone NOT NULL,
    consent_ip character varying,
    joined_at timestamp(6) without time zone NOT NULL,
    withdrawn_at timestamp(6) without time zone,
    left_at timestamp(6) without time zone,
    pseudonym character varying,
    pseudonymised_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    notifications_level character varying DEFAULT 'needs_me'::character varying NOT NULL,
    notifications_muted_until timestamp(6) without time zone,
    CONSTRAINT mukando_members_notifications_level CHECK (((notifications_level)::text = ANY ((ARRAY['all'::character varying, 'needs_me'::character varying, 'none'::character varying])::text[]))),
    CONSTRAINT mukando_members_user_or_pseudonym CHECK (((user_id IS NOT NULL) OR (pseudonymised_at IS NOT NULL)))
);


--
-- Name: mukando_members_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.mukando_members_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: mukando_members_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.mukando_members_id_seq OWNED BY public.mukando_members.id;


--
-- Name: mukando_swaps; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mukando_swaps (
    id bigint NOT NULL,
    cycle_id bigint NOT NULL,
    asked_by_member_id bigint NOT NULL,
    with_member_id bigint NOT NULL,
    status character varying DEFAULT 'pending'::character varying NOT NULL,
    decided_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT mukando_swaps_status CHECK (((status)::text = ANY ((ARRAY['pending'::character varying, 'accepted'::character varying, 'declined'::character varying, 'cancelled'::character varying])::text[]))),
    CONSTRAINT mukando_swaps_two_members CHECK ((asked_by_member_id <> with_member_id))
);


--
-- Name: mukando_swaps_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.mukando_swaps_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: mukando_swaps_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.mukando_swaps_id_seq OWNED BY public.mukando_swaps.id;


--
-- Name: mukando_turns; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mukando_turns (
    id bigint NOT NULL,
    cycle_id bigint NOT NULL,
    member_id bigint NOT NULL,
    month_index integer NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT mukando_turns_month_index CHECK ((month_index >= 0))
);


--
-- Name: mukando_turns_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.mukando_turns_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: mukando_turns_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.mukando_turns_id_seq OWNED BY public.mukando_turns.id;


--
-- Name: notification_preferences; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.notification_preferences (
    id bigint NOT NULL,
    user_id bigint NOT NULL,
    category character varying NOT NULL,
    push boolean DEFAULT true NOT NULL,
    options jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    email boolean DEFAULT true NOT NULL
);


--
-- Name: notification_preferences_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.notification_preferences_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: notification_preferences_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.notification_preferences_id_seq OWNED BY public.notification_preferences.id;


--
-- Name: notifications; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.notifications (
    id bigint NOT NULL,
    user_id bigint NOT NULL,
    household_id bigint,
    actor_id bigint,
    kind character varying NOT NULL,
    subject_type character varying,
    subject_id bigint,
    key character varying NOT NULL,
    bundle character varying,
    params jsonb DEFAULT '{}'::jsonb NOT NULL,
    count integer DEFAULT 1 NOT NULL,
    bumped_at timestamp(6) without time zone NOT NULL,
    seen_at timestamp(6) without time zone,
    read_at timestamp(6) without time zone,
    pushed_at timestamp(6) without time zone,
    held_until timestamp(6) without time zone,
    opened_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: notifications_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.notifications_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: notifications_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.notifications_id_seq OWNED BY public.notifications.id;


--
-- Name: piggy_milestones; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.piggy_milestones (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    envelope_id bigint NOT NULL,
    goal_cents bigint NOT NULL,
    threshold integer NOT NULL,
    reached_at timestamp(6) without time zone NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: piggy_milestones_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.piggy_milestones_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: piggy_milestones_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.piggy_milestones_id_seq OWNED BY public.piggy_milestones.id;


--
-- Name: postings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.postings (
    id bigint NOT NULL,
    entry_id bigint NOT NULL,
    household_id bigint NOT NULL,
    account_type character varying NOT NULL,
    account_id character varying NOT NULL,
    amount_cents bigint NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    currency_code character varying NOT NULL,
    CONSTRAINT postings_account_type CHECK (((account_type)::text = ANY ((ARRAY['Envelope'::character varying, 'External'::character varying])::text[]))),
    CONSTRAINT postings_external_accounts CHECK ((((account_type)::text <> 'External'::text) OR ((account_id)::text = ANY ((ARRAY['income'::character varying, 'expense'::character varying, 'exchange_cost'::character varying, 'adjustment'::character varying, 'loans'::character varying, 'exchange'::character varying, 'investments'::character varying])::text[]))))
);


--
-- Name: postings_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.postings_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: postings_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.postings_id_seq OWNED BY public.postings.id;


--
-- Name: product_aliases; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.product_aliases (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    product_id bigint NOT NULL,
    key character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: product_aliases_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.product_aliases_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: product_aliases_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.product_aliases_id_seq OWNED BY public.product_aliases.id;


--
-- Name: products; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.products (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    name character varying NOT NULL,
    key character varying NOT NULL,
    aisle character varying DEFAULT 'other'::character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    necessity character varying,
    suggested_necessity character varying,
    curated_at timestamp(6) without time zone,
    CONSTRAINT products_aisle CHECK (((aisle)::text = ANY ((ARRAY['produce'::character varying, 'dairy'::character varying, 'meat'::character varying, 'pantry'::character varying, 'household'::character varying, 'care'::character varying, 'other'::character varying])::text[]))),
    CONSTRAINT products_name_length CHECK (((char_length((name)::text) >= 1) AND (char_length((name)::text) <= 60))),
    CONSTRAINT products_necessity CHECK (((necessity IS NULL) OR ((necessity)::text = ANY ((ARRAY['need'::character varying, 'nice'::character varying])::text[])))),
    CONSTRAINT products_suggested_necessity CHECK (((suggested_necessity IS NULL) OR ((suggested_necessity)::text = ANY ((ARRAY['need'::character varying, 'nice'::character varying])::text[]))))
);


--
-- Name: products_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.products_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: products_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.products_id_seq OWNED BY public.products.id;


--
-- Name: purchase_lines; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.purchase_lines (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    product_id bigint NOT NULL,
    entry_id bigint NOT NULL,
    receipt_scan_id bigint,
    source character varying NOT NULL,
    name character varying NOT NULL,
    merchant character varying,
    purchased_on date NOT NULL,
    quantity numeric(10,3),
    size character varying,
    amount_cents bigint NOT NULL,
    currency_code character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    estimated boolean DEFAULT false NOT NULL,
    grocery_item_id bigint,
    CONSTRAINT purchase_lines_amount_positive CHECK ((amount_cents > 0)),
    CONSTRAINT purchase_lines_quantity_positive CHECK (((quantity IS NULL) OR (quantity > (0)::numeric))),
    CONSTRAINT purchase_lines_source CHECK (((source)::text = ANY ((ARRAY['receipt'::character varying, 'list'::character varying, 'manual'::character varying])::text[])))
);


--
-- Name: purchase_lines_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.purchase_lines_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: purchase_lines_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.purchase_lines_id_seq OWNED BY public.purchase_lines.id;


--
-- Name: receipt_scan_items; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.receipt_scan_items (
    id bigint NOT NULL,
    receipt_scan_id bigint NOT NULL,
    envelope_id bigint,
    "position" integer DEFAULT 0 NOT NULL,
    name character varying NOT NULL,
    amount_cents integer NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    product_name character varying,
    quantity numeric(10,3),
    size character varying
);


--
-- Name: receipt_scan_items_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.receipt_scan_items_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: receipt_scan_items_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.receipt_scan_items_id_seq OWNED BY public.receipt_scan_items.id;


--
-- Name: receipt_scans; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.receipt_scans (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    user_id bigint NOT NULL,
    source character varying DEFAULT 'camera'::character varying NOT NULL,
    status character varying DEFAULT 'reading'::character varying NOT NULL,
    merchant character varying,
    purchased_on date,
    total_cents integer,
    currency character varying,
    email_text text,
    error character varying,
    tokens integer DEFAULT 0 NOT NULL,
    confirmed_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT receipt_scans_source CHECK (((source)::text = ANY ((ARRAY['camera'::character varying, 'coach'::character varying, 'email'::character varying])::text[]))),
    CONSTRAINT receipt_scans_status CHECK (((status)::text = ANY ((ARRAY['reading'::character varying, 'ready'::character varying, 'failed'::character varying, 'confirmed'::character varying, 'discarded'::character varying])::text[])))
);


--
-- Name: receipt_scans_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.receipt_scans_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: receipt_scans_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.receipt_scans_id_seq OWNED BY public.receipt_scans.id;


--
-- Name: schema_migrations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.schema_migrations (
    version character varying NOT NULL
);


--
-- Name: sessions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sessions (
    id bigint NOT NULL,
    user_id bigint NOT NULL,
    ip_address character varying,
    user_agent character varying,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    token_digest character varying,
    name character varying,
    last_used_at timestamp(6) without time zone
);


--
-- Name: sessions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.sessions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: sessions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.sessions_id_seq OWNED BY public.sessions.id;


--
-- Name: spends; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.spends (
    id bigint NOT NULL,
    entry_id bigint NOT NULL,
    household_id bigint NOT NULL,
    budget_envelope_id bigint NOT NULL,
    cash_envelope_id bigint NOT NULL,
    amount_cents bigint NOT NULL,
    category character varying,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    receipt_scan_id bigint,
    CONSTRAINT spends_positive CHECK ((amount_cents > 0))
);


--
-- Name: spends_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.spends_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: spends_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.spends_id_seq OWNED BY public.spends.id;


--
-- Name: stamps; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.stamps (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    key character varying NOT NULL,
    awarded_at timestamp(6) without time zone NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: stamps_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.stamps_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: stamps_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.stamps_id_seq OWNED BY public.stamps.id;


--
-- Name: users; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.users (
    id bigint NOT NULL,
    email_address character varying NOT NULL,
    password_digest character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    first_name character varying DEFAULT ''::character varying NOT NULL,
    sound_enabled boolean DEFAULT true NOT NULL,
    magic_login_used_at timestamp(6) without time zone,
    tour_seen_at timestamp(6) without time zone,
    tour_dismissed_at timestamp(6) without time zone,
    tour_completed_at timestamp(6) without time zone,
    visa_sub character varying,
    disabled_at timestamp(6) without time zone,
    visa_linked_at timestamp(6) without time zone,
    visa_link_notice_version character varying,
    weekly_digest_opted_out_at timestamp(6) without time zone,
    table_style character varying DEFAULT 'grid'::character varying NOT NULL,
    terms_version character varying,
    terms_accepted_at timestamp(6) without time zone,
    closure_requested_at timestamp(6) without time zone,
    news_opted_out_at timestamp(6) without time zone,
    former_member_of_id bigint,
    bill_reminder_opted_out_at timestamp(6) without time zone,
    bill_reminder_days_before integer DEFAULT 3 NOT NULL,
    bill_reminder_at character varying DEFAULT '08:00'::character varying NOT NULL,
    privacy_notice_seen_version character varying,
    bill_reminder_show_amounts boolean DEFAULT false NOT NULL,
    accent character varying DEFAULT 'jacaranda'::character varying NOT NULL,
    appearance character varying DEFAULT 'system'::character varying NOT NULL,
    motion character varying DEFAULT 'system'::character varying NOT NULL,
    tour_version integer DEFAULT 2 NOT NULL,
    quiet_hours_enabled boolean DEFAULT true NOT NULL,
    quiet_hours_start character varying DEFAULT '21:00'::character varying NOT NULL,
    quiet_hours_end character varying DEFAULT '07:00'::character varying NOT NULL,
    CONSTRAINT users_accent CHECK (((accent)::text = ANY ((ARRAY['jacaranda'::character varying, 'kariba'::character varying, 'baobab'::character varying, 'msasa'::character varying, 'flamelily'::character varying, 'maize'::character varying, 'ink'::character varying])::text[]))),
    CONSTRAINT users_appearance CHECK (((appearance)::text = ANY ((ARRAY['system'::character varying, 'light'::character varying, 'dark'::character varying])::text[]))),
    CONSTRAINT users_bill_reminder_days_before CHECK (((bill_reminder_days_before >= 1) AND (bill_reminder_days_before <= 14))),
    CONSTRAINT users_motion CHECK (((motion)::text = ANY ((ARRAY['system'::character varying, 'reduced'::character varying])::text[]))),
    CONSTRAINT users_table_style CHECK (((table_style)::text = ANY ((ARRAY['grid'::character varying, 'list'::character varying, 'groups'::character varying])::text[])))
);


--
-- Name: users_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.users_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: users_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.users_id_seq OWNED BY public.users.id;


--
-- Name: web_push_subscriptions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.web_push_subscriptions (
    id bigint NOT NULL,
    user_id bigint NOT NULL,
    endpoint text NOT NULL,
    endpoint_digest character varying NOT NULL,
    p256dh text NOT NULL,
    auth text NOT NULL,
    user_agent character varying,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    last_delivered_at timestamp(6) without time zone,
    failure_count integer DEFAULT 0 NOT NULL
);


--
-- Name: web_push_subscriptions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.web_push_subscriptions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: web_push_subscriptions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.web_push_subscriptions_id_seq OWNED BY public.web_push_subscriptions.id;


--
-- Name: weekly_digests; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.weekly_digests (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    user_id bigint NOT NULL,
    period_start date NOT NULL,
    sent_at timestamp(6) without time zone NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: weekly_digests_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.weekly_digests_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: weekly_digests_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.weekly_digests_id_seq OWNED BY public.weekly_digests.id;


--
-- Name: write_offs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.write_offs (
    id bigint NOT NULL,
    entry_id bigint NOT NULL,
    household_id bigint NOT NULL,
    debtor_envelope_id bigint NOT NULL,
    creditor_envelope_id bigint NOT NULL,
    amount_cents bigint NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT write_offs_positive CHECK ((amount_cents > 0)),
    CONSTRAINT write_offs_two_envelopes CHECK ((debtor_envelope_id <> creditor_envelope_id))
);


--
-- Name: write_offs_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.write_offs_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: write_offs_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.write_offs_id_seq OWNED BY public.write_offs.id;


--
-- Name: action_mailbox_inbound_emails id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.action_mailbox_inbound_emails ALTER COLUMN id SET DEFAULT nextval('public.action_mailbox_inbound_emails_id_seq'::regclass);


--
-- Name: active_storage_attachments id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.active_storage_attachments ALTER COLUMN id SET DEFAULT nextval('public.active_storage_attachments_id_seq'::regclass);


--
-- Name: active_storage_blobs id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.active_storage_blobs ALTER COLUMN id SET DEFAULT nextval('public.active_storage_blobs_id_seq'::regclass);


--
-- Name: active_storage_variant_records id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.active_storage_variant_records ALTER COLUMN id SET DEFAULT nextval('public.active_storage_variant_records_id_seq'::regclass);


--
-- Name: allowance_transfers id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.allowance_transfers ALTER COLUMN id SET DEFAULT nextval('public.allowance_transfers_id_seq'::regclass);


--
-- Name: bill_occurrences id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_occurrences ALTER COLUMN id SET DEFAULT nextval('public.bill_occurrences_id_seq'::regclass);


--
-- Name: bill_payments id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_payments ALTER COLUMN id SET DEFAULT nextval('public.bill_payments_id_seq'::regclass);


--
-- Name: bill_reminders id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_reminders ALTER COLUMN id SET DEFAULT nextval('public.bill_reminders_id_seq'::regclass);


--
-- Name: bill_shares id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_shares ALTER COLUMN id SET DEFAULT nextval('public.bill_shares_id_seq'::regclass);


--
-- Name: bill_suggestion_dismissals id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_suggestion_dismissals ALTER COLUMN id SET DEFAULT nextval('public.bill_suggestion_dismissals_id_seq'::regclass);


--
-- Name: bills id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bills ALTER COLUMN id SET DEFAULT nextval('public.bills_id_seq'::regclass);


--
-- Name: cash_counts id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cash_counts ALTER COLUMN id SET DEFAULT nextval('public.cash_counts_id_seq'::regclass);


--
-- Name: cash_ins id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cash_ins ALTER COLUMN id SET DEFAULT nextval('public.cash_ins_id_seq'::regclass);


--
-- Name: charge_types id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.charge_types ALTER COLUMN id SET DEFAULT nextval('public.charge_types_id_seq'::regclass);


--
-- Name: coach_messages id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coach_messages ALTER COLUMN id SET DEFAULT nextval('public.coach_messages_id_seq'::regclass);


--
-- Name: coach_proposals id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coach_proposals ALTER COLUMN id SET DEFAULT nextval('public.coach_proposals_id_seq'::regclass);


--
-- Name: consents id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.consents ALTER COLUMN id SET DEFAULT nextval('public.consents_id_seq'::regclass);


--
-- Name: debt_events id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debt_events ALTER COLUMN id SET DEFAULT nextval('public.debt_events_id_seq'::regclass);


--
-- Name: debt_plans id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debt_plans ALTER COLUMN id SET DEFAULT nextval('public.debt_plans_id_seq'::regclass);


--
-- Name: debts id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debts ALTER COLUMN id SET DEFAULT nextval('public.debts_id_seq'::regclass);


--
-- Name: entries id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entries ALTER COLUMN id SET DEFAULT nextval('public.entries_id_seq'::regclass);


--
-- Name: entry_note_edits id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entry_note_edits ALTER COLUMN id SET DEFAULT nextval('public.entry_note_edits_id_seq'::regclass);


--
-- Name: envelope_groups id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.envelope_groups ALTER COLUMN id SET DEFAULT nextval('public.envelope_groups_id_seq'::regclass);


--
-- Name: envelopes id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.envelopes ALTER COLUMN id SET DEFAULT nextval('public.envelopes_id_seq'::regclass);


--
-- Name: exchanges id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.exchanges ALTER COLUMN id SET DEFAULT nextval('public.exchanges_id_seq'::regclass);


--
-- Name: expected_income_occurrences id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expected_income_occurrences ALTER COLUMN id SET DEFAULT nextval('public.expected_income_occurrences_id_seq'::regclass);


--
-- Name: expected_incomes id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expected_incomes ALTER COLUMN id SET DEFAULT nextval('public.expected_incomes_id_seq'::regclass);


--
-- Name: funding_sources id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.funding_sources ALTER COLUMN id SET DEFAULT nextval('public.funding_sources_id_seq'::regclass);


--
-- Name: grocery_items id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.grocery_items ALTER COLUMN id SET DEFAULT nextval('public.grocery_items_id_seq'::regclass);


--
-- Name: grocery_lists id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.grocery_lists ALTER COLUMN id SET DEFAULT nextval('public.grocery_lists_id_seq'::regclass);


--
-- Name: households id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.households ALTER COLUMN id SET DEFAULT nextval('public.households_id_seq'::regclass);


--
-- Name: idempotency_keys id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.idempotency_keys ALTER COLUMN id SET DEFAULT nextval('public.idempotency_keys_id_seq'::regclass);


--
-- Name: insights id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.insights ALTER COLUMN id SET DEFAULT nextval('public.insights_id_seq'::regclass);


--
-- Name: investment_charges id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investment_charges ALTER COLUMN id SET DEFAULT nextval('public.investment_charges_id_seq'::regclass);


--
-- Name: investment_payments id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investment_payments ALTER COLUMN id SET DEFAULT nextval('public.investment_payments_id_seq'::regclass);


--
-- Name: investments id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investments ALTER COLUMN id SET DEFAULT nextval('public.investments_id_seq'::regclass);


--
-- Name: invitations id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invitations ALTER COLUMN id SET DEFAULT nextval('public.invitations_id_seq'::regclass);


--
-- Name: loan_events id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_events ALTER COLUMN id SET DEFAULT nextval('public.loan_events_id_seq'::regclass);


--
-- Name: loan_instalments id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_instalments ALTER COLUMN id SET DEFAULT nextval('public.loan_instalments_id_seq'::regclass);


--
-- Name: loans id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans ALTER COLUMN id SET DEFAULT nextval('public.loans_id_seq'::regclass);


--
-- Name: memberships id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.memberships ALTER COLUMN id SET DEFAULT nextval('public.memberships_id_seq'::regclass);


--
-- Name: mukando_confirmations id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_confirmations ALTER COLUMN id SET DEFAULT nextval('public.mukando_confirmations_id_seq'::regclass);


--
-- Name: mukando_cycles id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_cycles ALTER COLUMN id SET DEFAULT nextval('public.mukando_cycles_id_seq'::regclass);


--
-- Name: mukando_entries id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_entries ALTER COLUMN id SET DEFAULT nextval('public.mukando_entries_id_seq'::regclass);


--
-- Name: mukando_groups id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_groups ALTER COLUMN id SET DEFAULT nextval('public.mukando_groups_id_seq'::regclass);


--
-- Name: mukando_invites id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_invites ALTER COLUMN id SET DEFAULT nextval('public.mukando_invites_id_seq'::regclass);


--
-- Name: mukando_loans id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_loans ALTER COLUMN id SET DEFAULT nextval('public.mukando_loans_id_seq'::regclass);


--
-- Name: mukando_locations id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_locations ALTER COLUMN id SET DEFAULT nextval('public.mukando_locations_id_seq'::regclass);


--
-- Name: mukando_members id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_members ALTER COLUMN id SET DEFAULT nextval('public.mukando_members_id_seq'::regclass);


--
-- Name: mukando_swaps id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_swaps ALTER COLUMN id SET DEFAULT nextval('public.mukando_swaps_id_seq'::regclass);


--
-- Name: mukando_turns id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_turns ALTER COLUMN id SET DEFAULT nextval('public.mukando_turns_id_seq'::regclass);


--
-- Name: notification_preferences id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notification_preferences ALTER COLUMN id SET DEFAULT nextval('public.notification_preferences_id_seq'::regclass);


--
-- Name: notifications id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notifications ALTER COLUMN id SET DEFAULT nextval('public.notifications_id_seq'::regclass);


--
-- Name: piggy_milestones id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.piggy_milestones ALTER COLUMN id SET DEFAULT nextval('public.piggy_milestones_id_seq'::regclass);


--
-- Name: postings id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.postings ALTER COLUMN id SET DEFAULT nextval('public.postings_id_seq'::regclass);


--
-- Name: product_aliases id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.product_aliases ALTER COLUMN id SET DEFAULT nextval('public.product_aliases_id_seq'::regclass);


--
-- Name: products id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.products ALTER COLUMN id SET DEFAULT nextval('public.products_id_seq'::regclass);


--
-- Name: purchase_lines id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.purchase_lines ALTER COLUMN id SET DEFAULT nextval('public.purchase_lines_id_seq'::regclass);


--
-- Name: receipt_scan_items id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.receipt_scan_items ALTER COLUMN id SET DEFAULT nextval('public.receipt_scan_items_id_seq'::regclass);


--
-- Name: receipt_scans id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.receipt_scans ALTER COLUMN id SET DEFAULT nextval('public.receipt_scans_id_seq'::regclass);


--
-- Name: sessions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sessions ALTER COLUMN id SET DEFAULT nextval('public.sessions_id_seq'::regclass);


--
-- Name: spends id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.spends ALTER COLUMN id SET DEFAULT nextval('public.spends_id_seq'::regclass);


--
-- Name: stamps id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stamps ALTER COLUMN id SET DEFAULT nextval('public.stamps_id_seq'::regclass);


--
-- Name: users id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users ALTER COLUMN id SET DEFAULT nextval('public.users_id_seq'::regclass);


--
-- Name: web_push_subscriptions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.web_push_subscriptions ALTER COLUMN id SET DEFAULT nextval('public.web_push_subscriptions_id_seq'::regclass);


--
-- Name: weekly_digests id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_digests ALTER COLUMN id SET DEFAULT nextval('public.weekly_digests_id_seq'::regclass);


--
-- Name: write_offs id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.write_offs ALTER COLUMN id SET DEFAULT nextval('public.write_offs_id_seq'::regclass);


--
-- Name: action_mailbox_inbound_emails action_mailbox_inbound_emails_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.action_mailbox_inbound_emails
    ADD CONSTRAINT action_mailbox_inbound_emails_pkey PRIMARY KEY (id);


--
-- Name: active_storage_attachments active_storage_attachments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.active_storage_attachments
    ADD CONSTRAINT active_storage_attachments_pkey PRIMARY KEY (id);


--
-- Name: active_storage_blobs active_storage_blobs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.active_storage_blobs
    ADD CONSTRAINT active_storage_blobs_pkey PRIMARY KEY (id);


--
-- Name: active_storage_variant_records active_storage_variant_records_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.active_storage_variant_records
    ADD CONSTRAINT active_storage_variant_records_pkey PRIMARY KEY (id);


--
-- Name: allowance_transfers allowance_transfers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.allowance_transfers
    ADD CONSTRAINT allowance_transfers_pkey PRIMARY KEY (id);


--
-- Name: ar_internal_metadata ar_internal_metadata_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ar_internal_metadata
    ADD CONSTRAINT ar_internal_metadata_pkey PRIMARY KEY (key);


--
-- Name: bill_occurrences bill_occurrences_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_occurrences
    ADD CONSTRAINT bill_occurrences_pkey PRIMARY KEY (id);


--
-- Name: bill_payments bill_payments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_payments
    ADD CONSTRAINT bill_payments_pkey PRIMARY KEY (id);


--
-- Name: bill_reminders bill_reminders_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_reminders
    ADD CONSTRAINT bill_reminders_pkey PRIMARY KEY (id);


--
-- Name: bill_shares bill_shares_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_shares
    ADD CONSTRAINT bill_shares_pkey PRIMARY KEY (id);


--
-- Name: bill_suggestion_dismissals bill_suggestion_dismissals_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_suggestion_dismissals
    ADD CONSTRAINT bill_suggestion_dismissals_pkey PRIMARY KEY (id);


--
-- Name: bills bills_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bills
    ADD CONSTRAINT bills_pkey PRIMARY KEY (id);


--
-- Name: cash_counts cash_counts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cash_counts
    ADD CONSTRAINT cash_counts_pkey PRIMARY KEY (id);


--
-- Name: cash_ins cash_ins_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cash_ins
    ADD CONSTRAINT cash_ins_pkey PRIMARY KEY (id);


--
-- Name: charge_types charge_types_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.charge_types
    ADD CONSTRAINT charge_types_pkey PRIMARY KEY (id);


--
-- Name: coach_messages coach_messages_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coach_messages
    ADD CONSTRAINT coach_messages_pkey PRIMARY KEY (id);


--
-- Name: coach_proposals coach_proposals_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coach_proposals
    ADD CONSTRAINT coach_proposals_pkey PRIMARY KEY (id);


--
-- Name: consents consents_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.consents
    ADD CONSTRAINT consents_pkey PRIMARY KEY (id);


--
-- Name: debt_events debt_events_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debt_events
    ADD CONSTRAINT debt_events_pkey PRIMARY KEY (id);


--
-- Name: debt_plans debt_plans_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debt_plans
    ADD CONSTRAINT debt_plans_pkey PRIMARY KEY (id);


--
-- Name: debts debts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debts
    ADD CONSTRAINT debts_pkey PRIMARY KEY (id);


--
-- Name: entries entries_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entries
    ADD CONSTRAINT entries_pkey PRIMARY KEY (id);


--
-- Name: entry_note_edits entry_note_edits_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entry_note_edits
    ADD CONSTRAINT entry_note_edits_pkey PRIMARY KEY (id);


--
-- Name: envelope_groups envelope_groups_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.envelope_groups
    ADD CONSTRAINT envelope_groups_pkey PRIMARY KEY (id);


--
-- Name: envelopes envelopes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.envelopes
    ADD CONSTRAINT envelopes_pkey PRIMARY KEY (id);


--
-- Name: exchanges exchanges_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.exchanges
    ADD CONSTRAINT exchanges_pkey PRIMARY KEY (id);


--
-- Name: expected_income_occurrences expected_income_occurrences_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expected_income_occurrences
    ADD CONSTRAINT expected_income_occurrences_pkey PRIMARY KEY (id);


--
-- Name: expected_incomes expected_incomes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expected_incomes
    ADD CONSTRAINT expected_incomes_pkey PRIMARY KEY (id);


--
-- Name: funding_sources funding_sources_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.funding_sources
    ADD CONSTRAINT funding_sources_pkey PRIMARY KEY (id);


--
-- Name: grocery_items grocery_items_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.grocery_items
    ADD CONSTRAINT grocery_items_pkey PRIMARY KEY (id);


--
-- Name: grocery_lists grocery_lists_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.grocery_lists
    ADD CONSTRAINT grocery_lists_pkey PRIMARY KEY (id);


--
-- Name: households households_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.households
    ADD CONSTRAINT households_pkey PRIMARY KEY (id);


--
-- Name: idempotency_keys idempotency_keys_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.idempotency_keys
    ADD CONSTRAINT idempotency_keys_pkey PRIMARY KEY (id);


--
-- Name: insights insights_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.insights
    ADD CONSTRAINT insights_pkey PRIMARY KEY (id);


--
-- Name: investment_charges investment_charges_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investment_charges
    ADD CONSTRAINT investment_charges_pkey PRIMARY KEY (id);


--
-- Name: investment_payments investment_payments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investment_payments
    ADD CONSTRAINT investment_payments_pkey PRIMARY KEY (id);


--
-- Name: investments investments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investments
    ADD CONSTRAINT investments_pkey PRIMARY KEY (id);


--
-- Name: invitations invitations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invitations
    ADD CONSTRAINT invitations_pkey PRIMARY KEY (id);


--
-- Name: loan_events loan_events_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_events
    ADD CONSTRAINT loan_events_pkey PRIMARY KEY (id);


--
-- Name: loan_instalments loan_instalments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_instalments
    ADD CONSTRAINT loan_instalments_pkey PRIMARY KEY (id);


--
-- Name: loans loans_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans
    ADD CONSTRAINT loans_pkey PRIMARY KEY (id);


--
-- Name: memberships memberships_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.memberships
    ADD CONSTRAINT memberships_pkey PRIMARY KEY (id);


--
-- Name: mukando_confirmations mukando_confirmations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_confirmations
    ADD CONSTRAINT mukando_confirmations_pkey PRIMARY KEY (id);


--
-- Name: mukando_cycles mukando_cycles_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_cycles
    ADD CONSTRAINT mukando_cycles_pkey PRIMARY KEY (id);


--
-- Name: mukando_entries mukando_entries_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_entries
    ADD CONSTRAINT mukando_entries_pkey PRIMARY KEY (id);


--
-- Name: mukando_groups mukando_groups_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_groups
    ADD CONSTRAINT mukando_groups_pkey PRIMARY KEY (id);


--
-- Name: mukando_invites mukando_invites_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_invites
    ADD CONSTRAINT mukando_invites_pkey PRIMARY KEY (id);


--
-- Name: mukando_loans mukando_loans_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_loans
    ADD CONSTRAINT mukando_loans_pkey PRIMARY KEY (id);


--
-- Name: mukando_locations mukando_locations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_locations
    ADD CONSTRAINT mukando_locations_pkey PRIMARY KEY (id);


--
-- Name: mukando_members mukando_members_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_members
    ADD CONSTRAINT mukando_members_pkey PRIMARY KEY (id);


--
-- Name: mukando_swaps mukando_swaps_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_swaps
    ADD CONSTRAINT mukando_swaps_pkey PRIMARY KEY (id);


--
-- Name: mukando_turns mukando_turns_one_member_per_month; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_turns
    ADD CONSTRAINT mukando_turns_one_member_per_month UNIQUE (cycle_id, month_index) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: mukando_turns mukando_turns_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_turns
    ADD CONSTRAINT mukando_turns_pkey PRIMARY KEY (id);


--
-- Name: notification_preferences notification_preferences_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notification_preferences
    ADD CONSTRAINT notification_preferences_pkey PRIMARY KEY (id);


--
-- Name: notifications notifications_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notifications
    ADD CONSTRAINT notifications_pkey PRIMARY KEY (id);


--
-- Name: piggy_milestones piggy_milestones_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.piggy_milestones
    ADD CONSTRAINT piggy_milestones_pkey PRIMARY KEY (id);


--
-- Name: postings postings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.postings
    ADD CONSTRAINT postings_pkey PRIMARY KEY (id);


--
-- Name: product_aliases product_aliases_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.product_aliases
    ADD CONSTRAINT product_aliases_pkey PRIMARY KEY (id);


--
-- Name: products products_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.products
    ADD CONSTRAINT products_pkey PRIMARY KEY (id);


--
-- Name: purchase_lines purchase_lines_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.purchase_lines
    ADD CONSTRAINT purchase_lines_pkey PRIMARY KEY (id);


--
-- Name: receipt_scan_items receipt_scan_items_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.receipt_scan_items
    ADD CONSTRAINT receipt_scan_items_pkey PRIMARY KEY (id);


--
-- Name: receipt_scans receipt_scans_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.receipt_scans
    ADD CONSTRAINT receipt_scans_pkey PRIMARY KEY (id);


--
-- Name: schema_migrations schema_migrations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.schema_migrations
    ADD CONSTRAINT schema_migrations_pkey PRIMARY KEY (version);


--
-- Name: sessions sessions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sessions
    ADD CONSTRAINT sessions_pkey PRIMARY KEY (id);


--
-- Name: spends spends_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.spends
    ADD CONSTRAINT spends_pkey PRIMARY KEY (id);


--
-- Name: stamps stamps_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stamps
    ADD CONSTRAINT stamps_pkey PRIMARY KEY (id);


--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (id);


--
-- Name: web_push_subscriptions web_push_subscriptions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.web_push_subscriptions
    ADD CONSTRAINT web_push_subscriptions_pkey PRIMARY KEY (id);


--
-- Name: weekly_digests weekly_digests_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_digests
    ADD CONSTRAINT weekly_digests_pkey PRIMARY KEY (id);


--
-- Name: write_offs write_offs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.write_offs
    ADD CONSTRAINT write_offs_pkey PRIMARY KEY (id);


--
-- Name: idx_on_household_id_expected_on_58da125d63; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_household_id_expected_on_58da125d63 ON public.expected_income_occurrences USING btree (household_id, expected_on);


--
-- Name: idx_on_household_id_product_id_4e93db0bb3; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_household_id_product_id_4e93db0bb3 ON public.bill_suggestion_dismissals USING btree (household_id, product_id);


--
-- Name: idx_on_household_id_product_id_purchased_on_62f6a4b692; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_household_id_product_id_purchased_on_62f6a4b692 ON public.purchase_lines USING btree (household_id, product_id, purchased_on);


--
-- Name: idx_on_household_id_user_id_created_at_b58b072c9f; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_household_id_user_id_created_at_b58b072c9f ON public.coach_messages USING btree (household_id, user_id, created_at);


--
-- Name: index_action_mailbox_inbound_emails_uniqueness; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_action_mailbox_inbound_emails_uniqueness ON public.action_mailbox_inbound_emails USING btree (message_id, message_checksum);


--
-- Name: index_active_storage_attachments_on_blob_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_active_storage_attachments_on_blob_id ON public.active_storage_attachments USING btree (blob_id);


--
-- Name: index_active_storage_attachments_uniqueness; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_active_storage_attachments_uniqueness ON public.active_storage_attachments USING btree (record_type, record_id, name, blob_id);


--
-- Name: index_active_storage_blobs_on_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_active_storage_blobs_on_key ON public.active_storage_blobs USING btree (key);


--
-- Name: index_active_storage_variant_records_uniqueness; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_active_storage_variant_records_uniqueness ON public.active_storage_variant_records USING btree (blob_id, variation_digest);


--
-- Name: index_allowance_transfers_on_cash_in_entry_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_allowance_transfers_on_cash_in_entry_id ON public.allowance_transfers USING btree (cash_in_entry_id);


--
-- Name: index_allowance_transfers_on_created_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_allowance_transfers_on_created_by_id ON public.allowance_transfers USING btree (created_by_id);


--
-- Name: index_allowance_transfers_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_allowance_transfers_on_household_id ON public.allowance_transfers USING btree (household_id);


--
-- Name: index_allowance_transfers_on_pocket_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_allowance_transfers_on_pocket_id ON public.allowance_transfers USING btree (pocket_id);


--
-- Name: index_allowance_transfers_on_recipient_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_allowance_transfers_on_recipient_id ON public.allowance_transfers USING btree (recipient_id);


--
-- Name: index_allowance_transfers_on_spend_entry_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_allowance_transfers_on_spend_entry_id ON public.allowance_transfers USING btree (spend_entry_id);


--
-- Name: index_bill_occurrences_on_bill_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_bill_occurrences_on_bill_id ON public.bill_occurrences USING btree (bill_id);


--
-- Name: index_bill_occurrences_on_bill_id_and_due_on; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_bill_occurrences_on_bill_id_and_due_on ON public.bill_occurrences USING btree (bill_id, due_on);


--
-- Name: index_bill_occurrences_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_bill_occurrences_on_household_id ON public.bill_occurrences USING btree (household_id);


--
-- Name: index_bill_occurrences_on_household_id_and_due_on; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_bill_occurrences_on_household_id_and_due_on ON public.bill_occurrences USING btree (household_id, due_on);


--
-- Name: index_bill_payments_on_bill_occurrence_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_bill_payments_on_bill_occurrence_id ON public.bill_payments USING btree (bill_occurrence_id);


--
-- Name: index_bill_payments_on_bill_occurrence_id_and_entry_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_bill_payments_on_bill_occurrence_id_and_entry_id ON public.bill_payments USING btree (bill_occurrence_id, entry_id);


--
-- Name: index_bill_payments_on_entry_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_bill_payments_on_entry_id ON public.bill_payments USING btree (entry_id);


--
-- Name: index_bill_payments_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_bill_payments_on_household_id ON public.bill_payments USING btree (household_id);


--
-- Name: index_bill_reminders_on_bill_occurrence_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_bill_reminders_on_bill_occurrence_id ON public.bill_reminders USING btree (bill_occurrence_id);


--
-- Name: index_bill_reminders_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_bill_reminders_on_household_id ON public.bill_reminders USING btree (household_id);


--
-- Name: index_bill_reminders_on_occurrence_user_channel_kind; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_bill_reminders_on_occurrence_user_channel_kind ON public.bill_reminders USING btree (bill_occurrence_id, user_id, channel, kind);


--
-- Name: index_bill_reminders_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_bill_reminders_on_user_id ON public.bill_reminders USING btree (user_id);


--
-- Name: index_bill_reminders_on_user_id_and_snoozed_on; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_bill_reminders_on_user_id_and_snoozed_on ON public.bill_reminders USING btree (user_id, snoozed_on);


--
-- Name: index_bill_shares_on_bill_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_bill_shares_on_bill_id ON public.bill_shares USING btree (bill_id);


--
-- Name: index_bill_shares_on_bill_id_and_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_bill_shares_on_bill_id_and_user_id ON public.bill_shares USING btree (bill_id, user_id);


--
-- Name: index_bill_shares_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_bill_shares_on_household_id ON public.bill_shares USING btree (household_id);


--
-- Name: index_bill_shares_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_bill_shares_on_user_id ON public.bill_shares USING btree (user_id);


--
-- Name: index_bill_suggestion_dismissals_on_product_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_bill_suggestion_dismissals_on_product_id ON public.bill_suggestion_dismissals USING btree (product_id);


--
-- Name: index_bills_on_created_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_bills_on_created_by_id ON public.bills USING btree (created_by_id);


--
-- Name: index_bills_on_envelope_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_bills_on_envelope_id ON public.bills USING btree (envelope_id);


--
-- Name: index_bills_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_bills_on_household_id ON public.bills USING btree (household_id);


--
-- Name: index_bills_on_household_id_and_archived_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_bills_on_household_id_and_archived_at ON public.bills USING btree (household_id, archived_at);


--
-- Name: index_cash_counts_on_counted_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_cash_counts_on_counted_by_id ON public.cash_counts USING btree (counted_by_id);


--
-- Name: index_cash_counts_on_entry_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_cash_counts_on_entry_id ON public.cash_counts USING btree (entry_id);


--
-- Name: index_cash_counts_on_envelope_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_cash_counts_on_envelope_id ON public.cash_counts USING btree (envelope_id);


--
-- Name: index_cash_counts_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_cash_counts_on_household_id ON public.cash_counts USING btree (household_id);


--
-- Name: index_cash_ins_on_entry_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_cash_ins_on_entry_id ON public.cash_ins USING btree (entry_id);


--
-- Name: index_cash_ins_on_funding_source_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_cash_ins_on_funding_source_id ON public.cash_ins USING btree (funding_source_id);


--
-- Name: index_cash_ins_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_cash_ins_on_household_id ON public.cash_ins USING btree (household_id);


--
-- Name: index_charge_types_on_household_and_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_charge_types_on_household_and_name ON public.charge_types USING btree (household_id, lower((name)::text));


--
-- Name: index_charge_types_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_charge_types_on_household_id ON public.charge_types USING btree (household_id);


--
-- Name: index_coach_messages_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_coach_messages_on_household_id ON public.coach_messages USING btree (household_id);


--
-- Name: index_coach_messages_on_receipt_scan_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_coach_messages_on_receipt_scan_id ON public.coach_messages USING btree (receipt_scan_id);


--
-- Name: index_coach_messages_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_coach_messages_on_user_id ON public.coach_messages USING btree (user_id);


--
-- Name: index_coach_proposals_on_coach_message_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_coach_proposals_on_coach_message_id ON public.coach_proposals USING btree (coach_message_id);


--
-- Name: index_coach_proposals_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_coach_proposals_on_household_id ON public.coach_proposals USING btree (household_id);


--
-- Name: index_coach_proposals_on_household_id_and_user_id_and_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_coach_proposals_on_household_id_and_user_id_and_status ON public.coach_proposals USING btree (household_id, user_id, status);


--
-- Name: index_coach_proposals_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_coach_proposals_on_user_id ON public.coach_proposals USING btree (user_id);


--
-- Name: index_consents_on_user_id_and_kind_and_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_consents_on_user_id_and_kind_and_id ON public.consents USING btree (user_id, kind, id);


--
-- Name: index_debt_events_on_actor_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_debt_events_on_actor_id ON public.debt_events USING btree (actor_id);


--
-- Name: index_debt_events_on_debt_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_debt_events_on_debt_id ON public.debt_events USING btree (debt_id);


--
-- Name: index_debt_events_on_debt_id_and_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_debt_events_on_debt_id_and_created_at ON public.debt_events USING btree (debt_id, created_at);


--
-- Name: index_debt_events_on_entry_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_debt_events_on_entry_id ON public.debt_events USING btree (entry_id);


--
-- Name: index_debt_events_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_debt_events_on_household_id ON public.debt_events USING btree (household_id);


--
-- Name: index_debt_plans_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_debt_plans_on_household_id ON public.debt_plans USING btree (household_id);


--
-- Name: index_debts_on_created_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_debts_on_created_by_id ON public.debts USING btree (created_by_id);


--
-- Name: index_debts_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_debts_on_household_id ON public.debts USING btree (household_id);


--
-- Name: index_debts_on_household_id_and_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_debts_on_household_id_and_status ON public.debts USING btree (household_id, status);


--
-- Name: index_entries_on_attributed_to_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_entries_on_attributed_to_id ON public.entries USING btree (attributed_to_id) WHERE (attributed_to_id IS NOT NULL);


--
-- Name: index_entries_on_created_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_entries_on_created_by_id ON public.entries USING btree (created_by_id);


--
-- Name: index_entries_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_entries_on_household_id ON public.entries USING btree (household_id);


--
-- Name: index_entries_on_household_id_and_occurred_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_entries_on_household_id_and_occurred_at ON public.entries USING btree (household_id, occurred_at);


--
-- Name: index_entries_on_id_and_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_entries_on_id_and_household_id ON public.entries USING btree (id, household_id);


--
-- Name: index_entries_on_reversed_entry_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_entries_on_reversed_entry_id ON public.entries USING btree (reversed_entry_id);


--
-- Name: index_entry_note_edits_on_entry_id_and_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_entry_note_edits_on_entry_id_and_created_at ON public.entry_note_edits USING btree (entry_id, created_at);


--
-- Name: index_entry_note_edits_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_entry_note_edits_on_household_id ON public.entry_note_edits USING btree (household_id);


--
-- Name: index_entry_note_edits_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_entry_note_edits_on_user_id ON public.entry_note_edits USING btree (user_id);


--
-- Name: index_envelope_groups_household_id_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_envelope_groups_household_id_id ON public.envelope_groups USING btree (household_id, id);


--
-- Name: index_envelope_groups_unique_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_envelope_groups_unique_name ON public.envelope_groups USING btree (household_id, lower((name)::text));


--
-- Name: index_envelopes_on_envelope_group_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_envelopes_on_envelope_group_id ON public.envelopes USING btree (envelope_group_id);


--
-- Name: index_envelopes_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_envelopes_on_household_id ON public.envelopes USING btree (household_id);


--
-- Name: index_envelopes_on_household_id_and_position; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_envelopes_on_household_id_and_position ON public.envelopes USING btree (household_id, "position");


--
-- Name: index_envelopes_on_owner_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_envelopes_on_owner_id ON public.envelopes USING btree (owner_id);


--
-- Name: index_envelopes_one_piggy_per_household; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_envelopes_one_piggy_per_household ON public.envelopes USING btree (household_id) WHERE ((kind)::text = 'piggy'::text);


--
-- Name: index_exchanges_on_entry_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_exchanges_on_entry_id ON public.exchanges USING btree (entry_id);


--
-- Name: index_exchanges_on_from_envelope_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_exchanges_on_from_envelope_id ON public.exchanges USING btree (from_envelope_id);


--
-- Name: index_exchanges_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_exchanges_on_household_id ON public.exchanges USING btree (household_id);


--
-- Name: index_exchanges_on_pair; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_exchanges_on_pair ON public.exchanges USING btree (household_id, from_currency_code, to_currency_code, created_at);


--
-- Name: index_exchanges_on_to_envelope_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_exchanges_on_to_envelope_id ON public.exchanges USING btree (to_envelope_id);


--
-- Name: index_expected_income_occurrences_on_expected_income_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_expected_income_occurrences_on_expected_income_id ON public.expected_income_occurrences USING btree (expected_income_id);


--
-- Name: index_expected_income_occurrences_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_expected_income_occurrences_on_household_id ON public.expected_income_occurrences USING btree (household_id);


--
-- Name: index_expected_income_occurrences_on_income_and_date; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_expected_income_occurrences_on_income_and_date ON public.expected_income_occurrences USING btree (expected_income_id, expected_on);


--
-- Name: index_expected_income_occurrences_on_received_entry_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_expected_income_occurrences_on_received_entry_id ON public.expected_income_occurrences USING btree (received_entry_id);


--
-- Name: index_expected_incomes_on_created_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_expected_incomes_on_created_by_id ON public.expected_incomes USING btree (created_by_id);


--
-- Name: index_expected_incomes_on_funding_source_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_expected_incomes_on_funding_source_id ON public.expected_incomes USING btree (funding_source_id);


--
-- Name: index_expected_incomes_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_expected_incomes_on_household_id ON public.expected_incomes USING btree (household_id);


--
-- Name: index_expected_incomes_on_household_id_and_archived_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_expected_incomes_on_household_id_and_archived_at ON public.expected_incomes USING btree (household_id, archived_at);


--
-- Name: index_funding_sources_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_funding_sources_on_household_id ON public.funding_sources USING btree (household_id);


--
-- Name: index_grocery_items_on_added_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_grocery_items_on_added_by_id ON public.grocery_items USING btree (added_by_id);


--
-- Name: index_grocery_items_on_claimed_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_grocery_items_on_claimed_by_id ON public.grocery_items USING btree (claimed_by_id);


--
-- Name: index_grocery_items_on_entry_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_grocery_items_on_entry_id ON public.grocery_items USING btree (entry_id);


--
-- Name: index_grocery_items_on_grocery_list_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_grocery_items_on_grocery_list_id ON public.grocery_items USING btree (grocery_list_id);


--
-- Name: index_grocery_items_on_grocery_list_id_and_done_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_grocery_items_on_grocery_list_id_and_done_at ON public.grocery_items USING btree (grocery_list_id, done_at);


--
-- Name: index_grocery_items_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_grocery_items_on_household_id ON public.grocery_items USING btree (household_id);


--
-- Name: index_grocery_items_on_receipt_scan_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_grocery_items_on_receipt_scan_id ON public.grocery_items USING btree (receipt_scan_id);


--
-- Name: index_grocery_items_on_ticked_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_grocery_items_on_ticked_by_id ON public.grocery_items USING btree (ticked_by_id);


--
-- Name: index_grocery_lists_on_created_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_grocery_lists_on_created_by_id ON public.grocery_lists USING btree (created_by_id);


--
-- Name: index_grocery_lists_on_envelope_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_grocery_lists_on_envelope_id ON public.grocery_lists USING btree (envelope_id);


--
-- Name: index_grocery_lists_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_grocery_lists_on_household_id ON public.grocery_lists USING btree (household_id);


--
-- Name: index_grocery_lists_on_household_id_and_archived_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_grocery_lists_on_household_id_and_archived_at ON public.grocery_lists USING btree (household_id, archived_at);


--
-- Name: index_households_on_join_code; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_households_on_join_code ON public.households USING btree (join_code);


--
-- Name: index_households_on_pocket_owner_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_households_on_pocket_owner_id ON public.households USING btree (pocket_owner_id);


--
-- Name: index_idempotency_keys_on_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_idempotency_keys_on_created_at ON public.idempotency_keys USING btree (created_at);


--
-- Name: index_idempotency_keys_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_idempotency_keys_on_household_id ON public.idempotency_keys USING btree (household_id);


--
-- Name: index_idempotency_keys_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_idempotency_keys_on_user_id ON public.idempotency_keys USING btree (user_id);


--
-- Name: index_idempotency_keys_on_user_id_and_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_idempotency_keys_on_user_id_and_key ON public.idempotency_keys USING btree (user_id, key);


--
-- Name: index_insights_on_household_id_and_period_start_and_kind; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_insights_on_household_id_and_period_start_and_kind ON public.insights USING btree (household_id, period_start, kind);


--
-- Name: index_investment_charges_on_charge_type_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_investment_charges_on_charge_type_id ON public.investment_charges USING btree (charge_type_id);


--
-- Name: index_investment_charges_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_investment_charges_on_household_id ON public.investment_charges USING btree (household_id);


--
-- Name: index_investment_charges_on_investment_payment_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_investment_charges_on_investment_payment_id ON public.investment_charges USING btree (investment_payment_id);


--
-- Name: index_investment_payments_on_entry_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_investment_payments_on_entry_id ON public.investment_payments USING btree (entry_id);


--
-- Name: index_investment_payments_on_envelope_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_investment_payments_on_envelope_id ON public.investment_payments USING btree (envelope_id);


--
-- Name: index_investment_payments_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_investment_payments_on_household_id ON public.investment_payments USING btree (household_id);


--
-- Name: index_investment_payments_on_investment_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_investment_payments_on_investment_id ON public.investment_payments USING btree (investment_id);


--
-- Name: index_investments_on_created_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_investments_on_created_by_id ON public.investments USING btree (created_by_id);


--
-- Name: index_investments_on_envelope_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_investments_on_envelope_id ON public.investments USING btree (envelope_id);


--
-- Name: index_investments_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_investments_on_household_id ON public.investments USING btree (household_id);


--
-- Name: index_investments_on_household_id_and_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_investments_on_household_id_and_status ON public.investments USING btree (household_id, status);


--
-- Name: index_invitations_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_invitations_on_household_id ON public.invitations USING btree (household_id);


--
-- Name: index_invitations_on_invited_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_invitations_on_invited_by_id ON public.invitations USING btree (invited_by_id);


--
-- Name: index_invitations_on_token; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_invitations_on_token ON public.invitations USING btree (token);


--
-- Name: index_loan_events_on_actor_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_loan_events_on_actor_id ON public.loan_events USING btree (actor_id);


--
-- Name: index_loan_events_on_entry_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_loan_events_on_entry_id ON public.loan_events USING btree (entry_id);


--
-- Name: index_loan_events_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_loan_events_on_household_id ON public.loan_events USING btree (household_id);


--
-- Name: index_loan_events_on_loan_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_loan_events_on_loan_id ON public.loan_events USING btree (loan_id);


--
-- Name: index_loan_events_on_pocket_entry_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_loan_events_on_pocket_entry_id ON public.loan_events USING btree (pocket_entry_id);


--
-- Name: index_loan_instalments_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_loan_instalments_on_household_id ON public.loan_instalments USING btree (household_id);


--
-- Name: index_loan_instalments_on_loan_id_and_position; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_loan_instalments_on_loan_id_and_position ON public.loan_instalments USING btree (loan_id, "position");


--
-- Name: index_loans_on_borrower_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_loans_on_borrower_id ON public.loans USING btree (borrower_id);


--
-- Name: index_loans_on_decided_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_loans_on_decided_by_id ON public.loans USING btree (decided_by_id);


--
-- Name: index_loans_on_destination_envelope_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_loans_on_destination_envelope_id ON public.loans USING btree (destination_envelope_id);


--
-- Name: index_loans_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_loans_on_household_id ON public.loans USING btree (household_id);


--
-- Name: index_loans_on_household_id_and_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_loans_on_household_id_and_status ON public.loans USING btree (household_id, status);


--
-- Name: index_loans_on_pocket_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_loans_on_pocket_id ON public.loans USING btree (pocket_id);


--
-- Name: index_loans_on_requested_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_loans_on_requested_by_id ON public.loans USING btree (requested_by_id);


--
-- Name: index_memberships_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_memberships_on_household_id ON public.memberships USING btree (household_id);


--
-- Name: index_memberships_on_household_id_and_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_memberships_on_household_id_and_user_id ON public.memberships USING btree (household_id, user_id);


--
-- Name: index_memberships_on_receipt_email_token; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_memberships_on_receipt_email_token ON public.memberships USING btree (receipt_email_token);


--
-- Name: index_memberships_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_memberships_on_user_id ON public.memberships USING btree (user_id);


--
-- Name: index_mukando_confirmations_on_entry_id_and_member_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_mukando_confirmations_on_entry_id_and_member_id ON public.mukando_confirmations USING btree (entry_id, member_id);


--
-- Name: index_mukando_confirmations_on_member_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_confirmations_on_member_id ON public.mukando_confirmations USING btree (member_id);


--
-- Name: index_mukando_cycles_on_closed_by_member_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_cycles_on_closed_by_member_id ON public.mukando_cycles USING btree (closed_by_member_id);


--
-- Name: index_mukando_cycles_on_group_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_cycles_on_group_id ON public.mukando_cycles USING btree (group_id);


--
-- Name: index_mukando_cycles_on_group_id_and_number; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_mukando_cycles_on_group_id_and_number ON public.mukando_cycles USING btree (group_id, number);


--
-- Name: index_mukando_cycles_on_started_by_member_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_cycles_on_started_by_member_id ON public.mukando_cycles USING btree (started_by_member_id);


--
-- Name: index_mukando_cycles_one_open; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_mukando_cycles_one_open ON public.mukando_cycles USING btree (group_id) WHERE ((status)::text = 'open'::text);


--
-- Name: index_mukando_entries_on_cycle_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_entries_on_cycle_id ON public.mukando_entries USING btree (cycle_id);


--
-- Name: index_mukando_entries_on_cycle_id_and_kind_and_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_entries_on_cycle_id_and_kind_and_status ON public.mukando_entries USING btree (cycle_id, kind, status);


--
-- Name: index_mukando_entries_on_from_location_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_entries_on_from_location_id ON public.mukando_entries USING btree (from_location_id);


--
-- Name: index_mukando_entries_on_group_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_entries_on_group_id ON public.mukando_entries USING btree (group_id);


--
-- Name: index_mukando_entries_on_loan_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_entries_on_loan_id ON public.mukando_entries USING btree (loan_id);


--
-- Name: index_mukando_entries_on_member_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_entries_on_member_id ON public.mukando_entries USING btree (member_id);


--
-- Name: index_mukando_entries_on_recorded_by_member_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_entries_on_recorded_by_member_id ON public.mukando_entries USING btree (recorded_by_member_id);


--
-- Name: index_mukando_entries_on_reverses_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_mukando_entries_on_reverses_id ON public.mukando_entries USING btree (reverses_id);


--
-- Name: index_mukando_entries_on_to_location_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_entries_on_to_location_id ON public.mukando_entries USING btree (to_location_id);


--
-- Name: index_mukando_entries_one_loan_out; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_mukando_entries_one_loan_out ON public.mukando_entries USING btree (loan_id) WHERE ((kind)::text = 'loan_out'::text);


--
-- Name: index_mukando_groups_on_keeper_member_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_groups_on_keeper_member_id ON public.mukando_groups USING btree (keeper_member_id);


--
-- Name: index_mukando_groups_on_keeper_offer_member_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_groups_on_keeper_offer_member_id ON public.mukando_groups USING btree (keeper_offer_member_id);


--
-- Name: index_mukando_invites_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_invites_on_expires_at ON public.mukando_invites USING btree (expires_at);


--
-- Name: index_mukando_invites_on_group_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_invites_on_group_id ON public.mukando_invites USING btree (group_id);


--
-- Name: index_mukando_invites_on_group_id_and_email; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_mukando_invites_on_group_id_and_email ON public.mukando_invites USING btree (group_id, email);


--
-- Name: index_mukando_invites_on_invited_by_member_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_invites_on_invited_by_member_id ON public.mukando_invites USING btree (invited_by_member_id);


--
-- Name: index_mukando_invites_on_token; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_mukando_invites_on_token ON public.mukando_invites USING btree (token);


--
-- Name: index_mukando_loans_on_borrower_member_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_loans_on_borrower_member_id ON public.mukando_loans USING btree (borrower_member_id);


--
-- Name: index_mukando_loans_on_cycle_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_loans_on_cycle_id ON public.mukando_loans USING btree (cycle_id);


--
-- Name: index_mukando_loans_on_group_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_loans_on_group_id ON public.mukando_loans USING btree (group_id);


--
-- Name: index_mukando_locations_on_group_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_locations_on_group_id ON public.mukando_locations USING btree (group_id);


--
-- Name: index_mukando_locations_on_holder_member_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_locations_on_holder_member_id ON public.mukando_locations USING btree (holder_member_id);


--
-- Name: index_mukando_members_on_group_id_and_position; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_mukando_members_on_group_id_and_position ON public.mukando_members USING btree (group_id, "position");


--
-- Name: index_mukando_members_on_group_id_and_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_mukando_members_on_group_id_and_user_id ON public.mukando_members USING btree (group_id, user_id) WHERE (user_id IS NOT NULL);


--
-- Name: index_mukando_members_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_members_on_user_id ON public.mukando_members USING btree (user_id);


--
-- Name: index_mukando_swaps_on_asked_by_member_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_swaps_on_asked_by_member_id ON public.mukando_swaps USING btree (asked_by_member_id);


--
-- Name: index_mukando_swaps_on_cycle_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_swaps_on_cycle_id ON public.mukando_swaps USING btree (cycle_id);


--
-- Name: index_mukando_swaps_on_with_member_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_swaps_on_with_member_id ON public.mukando_swaps USING btree (with_member_id);


--
-- Name: index_mukando_turns_on_cycle_id_and_member_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_mukando_turns_on_cycle_id_and_member_id ON public.mukando_turns USING btree (cycle_id, member_id);


--
-- Name: index_mukando_turns_on_member_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_mukando_turns_on_member_id ON public.mukando_turns USING btree (member_id);


--
-- Name: index_notification_preferences_on_user_id_and_category; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_notification_preferences_on_user_id_and_category ON public.notification_preferences USING btree (user_id, category);


--
-- Name: index_notifications_on_actor_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_notifications_on_actor_id ON public.notifications USING btree (actor_id);


--
-- Name: index_notifications_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_notifications_on_household_id ON public.notifications USING btree (household_id);


--
-- Name: index_notifications_on_subject_type_and_subject_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_notifications_on_subject_type_and_subject_id ON public.notifications USING btree (subject_type, subject_id);


--
-- Name: index_notifications_on_user_id_and_bundle_and_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_notifications_on_user_id_and_bundle_and_created_at ON public.notifications USING btree (user_id, bundle, created_at) WHERE (bundle IS NOT NULL);


--
-- Name: index_notifications_on_user_id_and_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_notifications_on_user_id_and_created_at ON public.notifications USING btree (user_id, created_at);


--
-- Name: index_notifications_on_user_id_and_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_notifications_on_user_id_and_key ON public.notifications USING btree (user_id, key);


--
-- Name: index_piggy_milestones_on_envelope_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_piggy_milestones_on_envelope_id ON public.piggy_milestones USING btree (envelope_id);


--
-- Name: index_piggy_milestones_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_piggy_milestones_on_household_id ON public.piggy_milestones USING btree (household_id);


--
-- Name: index_piggy_milestones_unique; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_piggy_milestones_unique ON public.piggy_milestones USING btree (envelope_id, goal_cents, threshold);


--
-- Name: index_postings_on_entry_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_postings_on_entry_id ON public.postings USING btree (entry_id);


--
-- Name: index_postings_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_postings_on_household_id ON public.postings USING btree (household_id);


--
-- Name: index_postings_on_household_id_and_account_type_and_account_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_postings_on_household_id_and_account_type_and_account_id ON public.postings USING btree (household_id, account_type, account_id);


--
-- Name: index_product_aliases_on_household_id_and_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_product_aliases_on_household_id_and_key ON public.product_aliases USING btree (household_id, key);


--
-- Name: index_product_aliases_on_product_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_product_aliases_on_product_id ON public.product_aliases USING btree (product_id);


--
-- Name: index_products_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_products_on_household_id ON public.products USING btree (household_id);


--
-- Name: index_products_on_household_id_and_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_products_on_household_id_and_key ON public.products USING btree (household_id, key);


--
-- Name: index_products_to_curate; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_products_to_curate ON public.products USING btree (household_id) WHERE (curated_at IS NULL);


--
-- Name: index_purchase_lines_on_entry_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_purchase_lines_on_entry_id ON public.purchase_lines USING btree (entry_id);


--
-- Name: index_purchase_lines_on_grocery_item_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_purchase_lines_on_grocery_item_id ON public.purchase_lines USING btree (grocery_item_id);


--
-- Name: index_purchase_lines_on_product_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_purchase_lines_on_product_id ON public.purchase_lines USING btree (product_id);


--
-- Name: index_purchase_lines_on_receipt_scan_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_purchase_lines_on_receipt_scan_id ON public.purchase_lines USING btree (receipt_scan_id);


--
-- Name: index_receipt_scan_items_on_envelope_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_receipt_scan_items_on_envelope_id ON public.receipt_scan_items USING btree (envelope_id);


--
-- Name: index_receipt_scan_items_on_receipt_scan_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_receipt_scan_items_on_receipt_scan_id ON public.receipt_scan_items USING btree (receipt_scan_id);


--
-- Name: index_receipt_scans_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_receipt_scans_on_household_id ON public.receipt_scans USING btree (household_id);


--
-- Name: index_receipt_scans_on_household_id_and_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_receipt_scans_on_household_id_and_created_at ON public.receipt_scans USING btree (household_id, created_at);


--
-- Name: index_receipt_scans_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_receipt_scans_on_user_id ON public.receipt_scans USING btree (user_id);


--
-- Name: index_sessions_on_token_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_sessions_on_token_digest ON public.sessions USING btree (token_digest) WHERE (token_digest IS NOT NULL);


--
-- Name: index_sessions_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_sessions_on_user_id ON public.sessions USING btree (user_id);


--
-- Name: index_spends_on_budget_envelope_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_spends_on_budget_envelope_id ON public.spends USING btree (budget_envelope_id);


--
-- Name: index_spends_on_cash_envelope_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_spends_on_cash_envelope_id ON public.spends USING btree (cash_envelope_id);


--
-- Name: index_spends_on_entry_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_spends_on_entry_id ON public.spends USING btree (entry_id);


--
-- Name: index_spends_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_spends_on_household_id ON public.spends USING btree (household_id);


--
-- Name: index_spends_on_receipt_scan_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_spends_on_receipt_scan_id ON public.spends USING btree (receipt_scan_id);


--
-- Name: index_stamps_on_household_id_and_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_stamps_on_household_id_and_key ON public.stamps USING btree (household_id, key);


--
-- Name: index_users_on_email_address; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_users_on_email_address ON public.users USING btree (email_address);


--
-- Name: index_users_on_former_member_of_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_users_on_former_member_of_id ON public.users USING btree (former_member_of_id);


--
-- Name: index_users_on_visa_sub; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_users_on_visa_sub ON public.users USING btree (visa_sub) WHERE (visa_sub IS NOT NULL);


--
-- Name: index_web_push_subscriptions_on_endpoint_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_web_push_subscriptions_on_endpoint_digest ON public.web_push_subscriptions USING btree (endpoint_digest);


--
-- Name: index_web_push_subscriptions_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_web_push_subscriptions_on_user_id ON public.web_push_subscriptions USING btree (user_id);


--
-- Name: index_weekly_digests_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_weekly_digests_on_user_id ON public.weekly_digests USING btree (user_id);


--
-- Name: index_weekly_digests_once_per_week; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_weekly_digests_once_per_week ON public.weekly_digests USING btree (household_id, user_id, period_start);


--
-- Name: index_write_offs_on_creditor_envelope_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_write_offs_on_creditor_envelope_id ON public.write_offs USING btree (creditor_envelope_id);


--
-- Name: index_write_offs_on_debtor_envelope_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_write_offs_on_debtor_envelope_id ON public.write_offs USING btree (debtor_envelope_id);


--
-- Name: index_write_offs_on_entry_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_write_offs_on_entry_id ON public.write_offs USING btree (entry_id);


--
-- Name: index_write_offs_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_write_offs_on_household_id ON public.write_offs USING btree (household_id);


--
-- Name: bills bills_fill_currency; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER bills_fill_currency BEFORE INSERT ON public.bills FOR EACH ROW EXECUTE FUNCTION public.fill_bill_currency();


--
-- Name: cash_ins cash_ins_fill_currency; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER cash_ins_fill_currency BEFORE INSERT ON public.cash_ins FOR EACH ROW EXECUTE FUNCTION public.fill_cash_in_currency();


--
-- Name: consents consents_no_update; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER consents_no_update BEFORE UPDATE ON public.consents FOR EACH ROW EXECUTE FUNCTION public.consents_append_only();


--
-- Name: envelopes envelopes_currency_change; Type: TRIGGER; Schema: public; Owner: -
--

CREATE CONSTRAINT TRIGGER envelopes_currency_change AFTER UPDATE OF currency_code ON public.envelopes DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION public.check_envelope_currency_change();


--
-- Name: envelopes envelopes_fill_currency; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER envelopes_fill_currency BEFORE INSERT ON public.envelopes FOR EACH ROW EXECUTE FUNCTION public.fill_currency_from_household();


--
-- Name: expected_incomes expected_incomes_fill_currency; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER expected_incomes_fill_currency BEFORE INSERT ON public.expected_incomes FOR EACH ROW EXECUTE FUNCTION public.fill_expected_income_currency();


--
-- Name: funding_sources funding_sources_fill_currency; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER funding_sources_fill_currency BEFORE INSERT ON public.funding_sources FOR EACH ROW EXECUTE FUNCTION public.fill_currency_from_household();


--
-- Name: postings postings_balanced; Type: TRIGGER; Schema: public; Owner: -
--

CREATE CONSTRAINT TRIGGER postings_balanced AFTER INSERT OR DELETE OR UPDATE ON public.postings DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION public.check_entry_balanced();


--
-- Name: postings postings_envelope_currency; Type: TRIGGER; Schema: public; Owner: -
--

CREATE CONSTRAINT TRIGGER postings_envelope_currency AFTER INSERT OR UPDATE ON public.postings DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION public.check_posting_envelope_currency();


--
-- Name: postings postings_fill_currency; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER postings_fill_currency BEFORE INSERT ON public.postings FOR EACH ROW EXECUTE FUNCTION public.fill_posting_currency();


--
-- Name: envelopes envelopes_envelope_group_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.envelopes
    ADD CONSTRAINT envelopes_envelope_group_fk FOREIGN KEY (household_id, envelope_group_id) REFERENCES public.envelope_groups(household_id, id) ON DELETE SET NULL (envelope_group_id);


--
-- Name: bills fk_rails_0109f983ac; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bills
    ADD CONSTRAINT fk_rails_0109f983ac FOREIGN KEY (envelope_id) REFERENCES public.envelopes(id) ON DELETE CASCADE;


--
-- Name: allowance_transfers fk_rails_04c8a890f3; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.allowance_transfers
    ADD CONSTRAINT fk_rails_04c8a890f3 FOREIGN KEY (cash_in_entry_id) REFERENCES public.entries(id) ON DELETE CASCADE;


--
-- Name: spends fk_rails_057348f0e3; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.spends
    ADD CONSTRAINT fk_rails_057348f0e3 FOREIGN KEY (receipt_scan_id) REFERENCES public.receipt_scans(id) ON DELETE SET NULL;


--
-- Name: notifications fk_rails_06a39bb8cc; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notifications
    ADD CONSTRAINT fk_rails_06a39bb8cc FOREIGN KEY (actor_id) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: spends fk_rails_0711250472; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.spends
    ADD CONSTRAINT fk_rails_0711250472 FOREIGN KEY (budget_envelope_id) REFERENCES public.envelopes(id);


--
-- Name: investments fk_rails_07319f6a7a; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investments
    ADD CONSTRAINT fk_rails_07319f6a7a FOREIGN KEY (created_by_id) REFERENCES public.users(id);


--
-- Name: loan_events fk_rails_0a5e2a3824; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_events
    ADD CONSTRAINT fk_rails_0a5e2a3824 FOREIGN KEY (pocket_entry_id) REFERENCES public.entries(id) ON DELETE SET NULL;


--
-- Name: entries fk_rails_0ca9798b6d; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entries
    ADD CONSTRAINT fk_rails_0ca9798b6d FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: piggy_milestones fk_rails_0efe91b129; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.piggy_milestones
    ADD CONSTRAINT fk_rails_0efe91b129 FOREIGN KEY (envelope_id) REFERENCES public.envelopes(id) ON DELETE CASCADE;


--
-- Name: exchanges fk_rails_11eb4d840d; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.exchanges
    ADD CONSTRAINT fk_rails_11eb4d840d FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: product_aliases fk_rails_11f90f487b; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.product_aliases
    ADD CONSTRAINT fk_rails_11f90f487b FOREIGN KEY (product_id) REFERENCES public.products(id) ON DELETE CASCADE;


--
-- Name: grocery_items fk_rails_1231c96147; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.grocery_items
    ADD CONSTRAINT fk_rails_1231c96147 FOREIGN KEY (added_by_id) REFERENCES public.users(id);


--
-- Name: expected_income_occurrences fk_rails_1254c5f8b0; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expected_income_occurrences
    ADD CONSTRAINT fk_rails_1254c5f8b0 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: allowance_transfers fk_rails_131b244625; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.allowance_transfers
    ADD CONSTRAINT fk_rails_131b244625 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: mukando_locations fk_rails_13a3de56f7; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_locations
    ADD CONSTRAINT fk_rails_13a3de56f7 FOREIGN KEY (group_id) REFERENCES public.mukando_groups(id) ON DELETE CASCADE;


--
-- Name: purchase_lines fk_rails_16af0d873e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.purchase_lines
    ADD CONSTRAINT fk_rails_16af0d873e FOREIGN KEY (product_id) REFERENCES public.products(id);


--
-- Name: mukando_entries fk_rails_16fa1c9f40; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_entries
    ADD CONSTRAINT fk_rails_16fa1c9f40 FOREIGN KEY (reverses_id) REFERENCES public.mukando_entries(id);


--
-- Name: grocery_items fk_rails_18d10edc96; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.grocery_items
    ADD CONSTRAINT fk_rails_18d10edc96 FOREIGN KEY (receipt_scan_id) REFERENCES public.receipt_scans(id) ON DELETE SET NULL;


--
-- Name: coach_proposals fk_rails_1ba2e53e02; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coach_proposals
    ADD CONSTRAINT fk_rails_1ba2e53e02 FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: bill_reminders fk_rails_1c111a9f75; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_reminders
    ADD CONSTRAINT fk_rails_1c111a9f75 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: debt_events fk_rails_1cfb9f2f25; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debt_events
    ADD CONSTRAINT fk_rails_1cfb9f2f25 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: receipt_scans fk_rails_20c3923189; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.receipt_scans
    ADD CONSTRAINT fk_rails_20c3923189 FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: bills fk_rails_2309d98731; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bills
    ADD CONSTRAINT fk_rails_2309d98731 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: cash_ins fk_rails_2386a2d9c2; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cash_ins
    ADD CONSTRAINT fk_rails_2386a2d9c2 FOREIGN KEY (funding_source_id) REFERENCES public.funding_sources(id);


--
-- Name: bill_suggestion_dismissals fk_rails_2500c3bb6c; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_suggestion_dismissals
    ADD CONSTRAINT fk_rails_2500c3bb6c FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: debt_plans fk_rails_2558a58508; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debt_plans
    ADD CONSTRAINT fk_rails_2558a58508 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: bill_reminders fk_rails_262a76ac1f; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_reminders
    ADD CONSTRAINT fk_rails_262a76ac1f FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: mukando_groups fk_rails_28a6afe56b; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_groups
    ADD CONSTRAINT fk_rails_28a6afe56b FOREIGN KEY (keeper_member_id) REFERENCES public.mukando_members(id);


--
-- Name: receipt_scan_items fk_rails_28db4ec700; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.receipt_scan_items
    ADD CONSTRAINT fk_rails_28db4ec700 FOREIGN KEY (receipt_scan_id) REFERENCES public.receipt_scans(id) ON DELETE CASCADE;


--
-- Name: grocery_items fk_rails_2b68e0cdd7; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.grocery_items
    ADD CONSTRAINT fk_rails_2b68e0cdd7 FOREIGN KEY (entry_id) REFERENCES public.entries(id) ON DELETE SET NULL;


--
-- Name: cash_counts fk_rails_2be2ff0e2c; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cash_counts
    ADD CONSTRAINT fk_rails_2be2ff0e2c FOREIGN KEY (entry_id) REFERENCES public.entries(id) ON DELETE SET NULL;


--
-- Name: idempotency_keys fk_rails_2c7ffe458e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.idempotency_keys
    ADD CONSTRAINT fk_rails_2c7ffe458e FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: bill_reminders fk_rails_2d06547076; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_reminders
    ADD CONSTRAINT fk_rails_2d06547076 FOREIGN KEY (bill_occurrence_id) REFERENCES public.bill_occurrences(id) ON DELETE CASCADE;


--
-- Name: cash_counts fk_rails_2ea89e9d41; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cash_counts
    ADD CONSTRAINT fk_rails_2ea89e9d41 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: bill_shares fk_rails_2ecd4b39f0; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_shares
    ADD CONSTRAINT fk_rails_2ecd4b39f0 FOREIGN KEY (bill_id) REFERENCES public.bills(id) ON DELETE CASCADE;


--
-- Name: bill_shares fk_rails_2f602bd0d2; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_shares
    ADD CONSTRAINT fk_rails_2f602bd0d2 FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: entry_note_edits fk_rails_3200ef5041; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entry_note_edits
    ADD CONSTRAINT fk_rails_3200ef5041 FOREIGN KEY (entry_id) REFERENCES public.entries(id) ON DELETE CASCADE;


--
-- Name: mukando_entries fk_rails_334cdfba66; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_entries
    ADD CONSTRAINT fk_rails_334cdfba66 FOREIGN KEY (from_location_id) REFERENCES public.mukando_locations(id);


--
-- Name: cash_counts fk_rails_3363a73bd2; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cash_counts
    ADD CONSTRAINT fk_rails_3363a73bd2 FOREIGN KEY (envelope_id) REFERENCES public.envelopes(id) ON DELETE CASCADE;


--
-- Name: receipt_scans fk_rails_33894a3162; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.receipt_scans
    ADD CONSTRAINT fk_rails_33894a3162 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: entries fk_rails_367d1ab731; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entries
    ADD CONSTRAINT fk_rails_367d1ab731 FOREIGN KEY (created_by_id) REFERENCES public.users(id);


--
-- Name: grocery_items fk_rails_36c5e828f8; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.grocery_items
    ADD CONSTRAINT fk_rails_36c5e828f8 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: loans fk_rails_39af5cd4fe; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans
    ADD CONSTRAINT fk_rails_39af5cd4fe FOREIGN KEY (pocket_id) REFERENCES public.households(id) ON DELETE SET NULL;


--
-- Name: mukando_turns fk_rails_3a6caceadd; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_turns
    ADD CONSTRAINT fk_rails_3a6caceadd FOREIGN KEY (cycle_id) REFERENCES public.mukando_cycles(id) ON DELETE CASCADE;


--
-- Name: loans fk_rails_3d4269c174; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans
    ADD CONSTRAINT fk_rails_3d4269c174 FOREIGN KEY (borrower_id) REFERENCES public.users(id);


--
-- Name: entries fk_rails_43956d4d2a; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entries
    ADD CONSTRAINT fk_rails_43956d4d2a FOREIGN KEY (reversed_entry_id) REFERENCES public.entries(id) ON DELETE CASCADE;


--
-- Name: allowance_transfers fk_rails_446efd410f; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.allowance_transfers
    ADD CONSTRAINT fk_rails_446efd410f FOREIGN KEY (recipient_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: investment_charges fk_rails_44d516b8dd; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investment_charges
    ADD CONSTRAINT fk_rails_44d516b8dd FOREIGN KEY (charge_type_id) REFERENCES public.charge_types(id);


--
-- Name: debts fk_rails_44faaae521; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debts
    ADD CONSTRAINT fk_rails_44faaae521 FOREIGN KEY (created_by_id) REFERENCES public.users(id);


--
-- Name: postings fk_rails_454e1978be; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.postings
    ADD CONSTRAINT fk_rails_454e1978be FOREIGN KEY (entry_id) REFERENCES public.entries(id) ON DELETE CASCADE;


--
-- Name: mukando_entries fk_rails_4768f048fa; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_entries
    ADD CONSTRAINT fk_rails_4768f048fa FOREIGN KEY (cycle_id) REFERENCES public.mukando_cycles(id);


--
-- Name: entry_note_edits fk_rails_486b9539fa; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entry_note_edits
    ADD CONSTRAINT fk_rails_486b9539fa FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: memberships fk_rails_496065fdb2; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.memberships
    ADD CONSTRAINT fk_rails_496065fdb2 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: loan_events fk_rails_4aa3fafeaf; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_events
    ADD CONSTRAINT fk_rails_4aa3fafeaf FOREIGN KEY (actor_id) REFERENCES public.users(id);


--
-- Name: piggy_milestones fk_rails_4b60487143; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.piggy_milestones
    ADD CONSTRAINT fk_rails_4b60487143 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: insights fk_rails_4cfd30b8c4; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.insights
    ADD CONSTRAINT fk_rails_4cfd30b8c4 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: stamps fk_rails_4fcb2b6cc4; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stamps
    ADD CONSTRAINT fk_rails_4fcb2b6cc4 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: investments fk_rails_5167d6d20c; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investments
    ADD CONSTRAINT fk_rails_5167d6d20c FOREIGN KEY (envelope_id) REFERENCES public.envelopes(id) ON DELETE SET NULL;


--
-- Name: coach_proposals fk_rails_53070611d7; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coach_proposals
    ADD CONSTRAINT fk_rails_53070611d7 FOREIGN KEY (coach_message_id) REFERENCES public.coach_messages(id) ON DELETE CASCADE;


--
-- Name: bill_suggestion_dismissals fk_rails_535a6c0e7f; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_suggestion_dismissals
    ADD CONSTRAINT fk_rails_535a6c0e7f FOREIGN KEY (product_id) REFERENCES public.products(id) ON DELETE CASCADE;


--
-- Name: purchase_lines fk_rails_5a31094374; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.purchase_lines
    ADD CONSTRAINT fk_rails_5a31094374 FOREIGN KEY (grocery_item_id) REFERENCES public.grocery_items(id) ON DELETE SET NULL;


--
-- Name: receipt_scan_items fk_rails_5a85b14565; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.receipt_scan_items
    ADD CONSTRAINT fk_rails_5a85b14565 FOREIGN KEY (envelope_id) REFERENCES public.envelopes(id) ON DELETE SET NULL;


--
-- Name: mukando_entries fk_rails_5a8894627d; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_entries
    ADD CONSTRAINT fk_rails_5a8894627d FOREIGN KEY (group_id) REFERENCES public.mukando_groups(id) ON DELETE CASCADE;


--
-- Name: grocery_items fk_rails_5b308d95cb; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.grocery_items
    ADD CONSTRAINT fk_rails_5b308d95cb FOREIGN KEY (claimed_by_id) REFERENCES public.users(id);


--
-- Name: allowance_transfers fk_rails_5bea2bcefe; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.allowance_transfers
    ADD CONSTRAINT fk_rails_5bea2bcefe FOREIGN KEY (created_by_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: notifications fk_rails_5c22549406; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notifications
    ADD CONSTRAINT fk_rails_5c22549406 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: debt_events fk_rails_5c8033b97e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debt_events
    ADD CONSTRAINT fk_rails_5c8033b97e FOREIGN KEY (debt_id) REFERENCES public.debts(id) ON DELETE CASCADE;


--
-- Name: bill_payments fk_rails_5c8d56de70; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_payments
    ADD CONSTRAINT fk_rails_5c8d56de70 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: investment_charges fk_rails_5d07b0dfd1; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investment_charges
    ADD CONSTRAINT fk_rails_5d07b0dfd1 FOREIGN KEY (investment_payment_id) REFERENCES public.investment_payments(id) ON DELETE CASCADE;


--
-- Name: mukando_locations fk_rails_5d1f20eda8; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_locations
    ADD CONSTRAINT fk_rails_5d1f20eda8 FOREIGN KEY (holder_member_id) REFERENCES public.mukando_members(id);


--
-- Name: loans fk_rails_5d30e7aa4b; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans
    ADD CONSTRAINT fk_rails_5d30e7aa4b FOREIGN KEY (decided_by_id) REFERENCES public.users(id);


--
-- Name: entries fk_rails_5d6e8af222; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entries
    ADD CONSTRAINT fk_rails_5d6e8af222 FOREIGN KEY (attributed_to_id) REFERENCES public.users(id);


--
-- Name: loan_events fk_rails_5dd8f62a7f; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_events
    ADD CONSTRAINT fk_rails_5dd8f62a7f FOREIGN KEY (loan_id) REFERENCES public.loans(id) ON DELETE CASCADE;


--
-- Name: grocery_items fk_rails_5f914b77c4; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.grocery_items
    ADD CONSTRAINT fk_rails_5f914b77c4 FOREIGN KEY (ticked_by_id) REFERENCES public.users(id);


--
-- Name: allowance_transfers fk_rails_622a40af98; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.allowance_transfers
    ADD CONSTRAINT fk_rails_622a40af98 FOREIGN KEY (pocket_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: investment_payments fk_rails_6295736c01; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investment_payments
    ADD CONSTRAINT fk_rails_6295736c01 FOREIGN KEY (investment_id) REFERENCES public.investments(id) ON DELETE CASCADE;


--
-- Name: allowance_transfers fk_rails_6304da5a11; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.allowance_transfers
    ADD CONSTRAINT fk_rails_6304da5a11 FOREIGN KEY (spend_entry_id) REFERENCES public.entries(id) ON DELETE CASCADE;


--
-- Name: investments fk_rails_63cd5018b6; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investments
    ADD CONSTRAINT fk_rails_63cd5018b6 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: loans fk_rails_63cea70a30; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans
    ADD CONSTRAINT fk_rails_63cea70a30 FOREIGN KEY (destination_envelope_id) REFERENCES public.envelopes(id);


--
-- Name: users fk_rails_6701ef4166; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT fk_rails_6701ef4166 FOREIGN KEY (former_member_of_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: entry_note_edits fk_rails_674c50e3ed; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entry_note_edits
    ADD CONSTRAINT fk_rails_674c50e3ed FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: investment_payments fk_rails_684530e21b; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investment_payments
    ADD CONSTRAINT fk_rails_684530e21b FOREIGN KEY (entry_id) REFERENCES public.entries(id) ON DELETE CASCADE;


--
-- Name: envelopes fk_rails_69663f6513; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.envelopes
    ADD CONSTRAINT fk_rails_69663f6513 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: loan_events fk_rails_6a325b9914; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_events
    ADD CONSTRAINT fk_rails_6a325b9914 FOREIGN KEY (entry_id) REFERENCES public.entries(id) ON DELETE CASCADE;


--
-- Name: bill_payments fk_rails_6e18c38529; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_payments
    ADD CONSTRAINT fk_rails_6e18c38529 FOREIGN KEY (bill_occurrence_id) REFERENCES public.bill_occurrences(id) ON DELETE CASCADE;


--
-- Name: grocery_lists fk_rails_6fae980060; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.grocery_lists
    ADD CONSTRAINT fk_rails_6fae980060 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: mukando_groups fk_rails_71f4b67928; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_groups
    ADD CONSTRAINT fk_rails_71f4b67928 FOREIGN KEY (keeper_offer_member_id) REFERENCES public.mukando_members(id) ON DELETE SET NULL;


--
-- Name: write_offs fk_rails_7388cd6bc1; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.write_offs
    ADD CONSTRAINT fk_rails_7388cd6bc1 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: exchanges fk_rails_73e28b4a09; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.exchanges
    ADD CONSTRAINT fk_rails_73e28b4a09 FOREIGN KEY (to_envelope_id) REFERENCES public.envelopes(id);


--
-- Name: sessions fk_rails_758836b4f0; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sessions
    ADD CONSTRAINT fk_rails_758836b4f0 FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: purchase_lines fk_rails_766da9dd7e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.purchase_lines
    ADD CONSTRAINT fk_rails_766da9dd7e FOREIGN KEY (receipt_scan_id) REFERENCES public.receipt_scans(id) ON DELETE SET NULL;


--
-- Name: mukando_entries fk_rails_76cbdb82be; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_entries
    ADD CONSTRAINT fk_rails_76cbdb82be FOREIGN KEY (loan_id) REFERENCES public.mukando_loans(id);


--
-- Name: loans fk_rails_77a842a470; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans
    ADD CONSTRAINT fk_rails_77a842a470 FOREIGN KEY (requested_by_id) REFERENCES public.users(id);


--
-- Name: mukando_swaps fk_rails_7c329fb945; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_swaps
    ADD CONSTRAINT fk_rails_7c329fb945 FOREIGN KEY (asked_by_member_id) REFERENCES public.mukando_members(id);


--
-- Name: invitations fk_rails_7c90338b97; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invitations
    ADD CONSTRAINT fk_rails_7c90338b97 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: expected_income_occurrences fk_rails_7c98fb2981; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expected_income_occurrences
    ADD CONSTRAINT fk_rails_7c98fb2981 FOREIGN KEY (received_entry_id) REFERENCES public.entries(id) ON DELETE SET NULL;


--
-- Name: mukando_members fk_rails_7f57d2c8f6; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_members
    ADD CONSTRAINT fk_rails_7f57d2c8f6 FOREIGN KEY (group_id) REFERENCES public.mukando_groups(id) ON DELETE CASCADE;


--
-- Name: coach_messages fk_rails_8376f6bb18; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coach_messages
    ADD CONSTRAINT fk_rails_8376f6bb18 FOREIGN KEY (receipt_scan_id) REFERENCES public.receipt_scans(id) ON DELETE SET NULL;


--
-- Name: mukando_loans fk_rails_83d64a3fd2; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_loans
    ADD CONSTRAINT fk_rails_83d64a3fd2 FOREIGN KEY (cycle_id) REFERENCES public.mukando_cycles(id);


--
-- Name: debts fk_rails_8401542038; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debts
    ADD CONSTRAINT fk_rails_8401542038 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: mukando_entries fk_rails_859872b246; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_entries
    ADD CONSTRAINT fk_rails_859872b246 FOREIGN KEY (member_id) REFERENCES public.mukando_members(id);


--
-- Name: mukando_entries fk_rails_85c2d9f831; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_entries
    ADD CONSTRAINT fk_rails_85c2d9f831 FOREIGN KEY (to_location_id) REFERENCES public.mukando_locations(id);


--
-- Name: postings fk_rails_885fa72af8; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.postings
    ADD CONSTRAINT fk_rails_885fa72af8 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: bill_occurrences fk_rails_8a7e82a089; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_occurrences
    ADD CONSTRAINT fk_rails_8a7e82a089 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: grocery_items fk_rails_8be729796f; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.grocery_items
    ADD CONSTRAINT fk_rails_8be729796f FOREIGN KEY (grocery_list_id) REFERENCES public.grocery_lists(id) ON DELETE CASCADE;


--
-- Name: investment_payments fk_rails_8ce4b901ae; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investment_payments
    ADD CONSTRAINT fk_rails_8ce4b901ae FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: notification_preferences fk_rails_9503aade25; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notification_preferences
    ADD CONSTRAINT fk_rails_9503aade25 FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: spends fk_rails_96ada03230; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.spends
    ADD CONSTRAINT fk_rails_96ada03230 FOREIGN KEY (entry_id) REFERENCES public.entries(id) ON DELETE CASCADE;


--
-- Name: idempotency_keys fk_rails_96c4cbd0a9; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.idempotency_keys
    ADD CONSTRAINT fk_rails_96c4cbd0a9 FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: memberships fk_rails_99326fb65d; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.memberships
    ADD CONSTRAINT fk_rails_99326fb65d FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: active_storage_variant_records fk_rails_993965df05; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.active_storage_variant_records
    ADD CONSTRAINT fk_rails_993965df05 FOREIGN KEY (blob_id) REFERENCES public.active_storage_blobs(id);


--
-- Name: bills fk_rails_9b100a5025; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bills
    ADD CONSTRAINT fk_rails_9b100a5025 FOREIGN KEY (created_by_id) REFERENCES public.users(id);


--
-- Name: mukando_cycles fk_rails_9b9483e738; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_cycles
    ADD CONSTRAINT fk_rails_9b9483e738 FOREIGN KEY (closed_by_member_id) REFERENCES public.mukando_members(id);


--
-- Name: mukando_invites fk_rails_9d90d68691; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_invites
    ADD CONSTRAINT fk_rails_9d90d68691 FOREIGN KEY (group_id) REFERENCES public.mukando_groups(id) ON DELETE CASCADE;


--
-- Name: write_offs fk_rails_9dd3d66fa7; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.write_offs
    ADD CONSTRAINT fk_rails_9dd3d66fa7 FOREIGN KEY (debtor_envelope_id) REFERENCES public.envelopes(id);


--
-- Name: expected_incomes fk_rails_a0dd734e2b; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expected_incomes
    ADD CONSTRAINT fk_rails_a0dd734e2b FOREIGN KEY (funding_source_id) REFERENCES public.funding_sources(id) ON DELETE CASCADE;


--
-- Name: spends fk_rails_a23c76b196; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.spends
    ADD CONSTRAINT fk_rails_a23c76b196 FOREIGN KEY (cash_envelope_id) REFERENCES public.envelopes(id);


--
-- Name: coach_proposals fk_rails_a4ff391de5; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coach_proposals
    ADD CONSTRAINT fk_rails_a4ff391de5 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: write_offs fk_rails_a96a080b96; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.write_offs
    ADD CONSTRAINT fk_rails_a96a080b96 FOREIGN KEY (entry_id) REFERENCES public.entries(id) ON DELETE CASCADE;


--
-- Name: coach_messages fk_rails_aa20c5f21f; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coach_messages
    ADD CONSTRAINT fk_rails_aa20c5f21f FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: envelope_groups fk_rails_abbeacd44c; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.envelope_groups
    ADD CONSTRAINT fk_rails_abbeacd44c FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: expected_incomes fk_rails_ac67cd6dc0; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expected_incomes
    ADD CONSTRAINT fk_rails_ac67cd6dc0 FOREIGN KEY (created_by_id) REFERENCES public.users(id);


--
-- Name: mukando_cycles fk_rails_ae4987096c; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_cycles
    ADD CONSTRAINT fk_rails_ae4987096c FOREIGN KEY (started_by_member_id) REFERENCES public.mukando_members(id);


--
-- Name: expected_incomes fk_rails_aeb0437a5e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expected_incomes
    ADD CONSTRAINT fk_rails_aeb0437a5e FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: web_push_subscriptions fk_rails_b006f28dac; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.web_push_subscriptions
    ADD CONSTRAINT fk_rails_b006f28dac FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: notifications fk_rails_b080fb4855; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notifications
    ADD CONSTRAINT fk_rails_b080fb4855 FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: product_aliases fk_rails_b1139578f8; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.product_aliases
    ADD CONSTRAINT fk_rails_b1139578f8 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: mukando_confirmations fk_rails_b282b199e3; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_confirmations
    ADD CONSTRAINT fk_rails_b282b199e3 FOREIGN KEY (entry_id) REFERENCES public.mukando_entries(id) ON DELETE CASCADE;


--
-- Name: envelopes fk_rails_b57b6bd2ad; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.envelopes
    ADD CONSTRAINT fk_rails_b57b6bd2ad FOREIGN KEY (owner_id) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: investment_payments fk_rails_b679ecaf09; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investment_payments
    ADD CONSTRAINT fk_rails_b679ecaf09 FOREIGN KEY (envelope_id) REFERENCES public.envelopes(id);


--
-- Name: bill_payments fk_rails_b7915d2220; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_payments
    ADD CONSTRAINT fk_rails_b7915d2220 FOREIGN KEY (entry_id) REFERENCES public.entries(id) ON DELETE CASCADE;


--
-- Name: weekly_digests fk_rails_b81375ba67; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_digests
    ADD CONSTRAINT fk_rails_b81375ba67 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: mukando_loans fk_rails_b8962678d1; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_loans
    ADD CONSTRAINT fk_rails_b8962678d1 FOREIGN KEY (borrower_member_id) REFERENCES public.mukando_members(id);


--
-- Name: expected_income_occurrences fk_rails_bca9c36d7e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expected_income_occurrences
    ADD CONSTRAINT fk_rails_bca9c36d7e FOREIGN KEY (expected_income_id) REFERENCES public.expected_incomes(id) ON DELETE CASCADE;


--
-- Name: households fk_rails_bce0fdc98b; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.households
    ADD CONSTRAINT fk_rails_bce0fdc98b FOREIGN KEY (pocket_owner_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: write_offs fk_rails_bd75763095; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.write_offs
    ADD CONSTRAINT fk_rails_bd75763095 FOREIGN KEY (creditor_envelope_id) REFERENCES public.envelopes(id);


--
-- Name: coach_messages fk_rails_c02d43f6a6; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coach_messages
    ADD CONSTRAINT fk_rails_c02d43f6a6 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: active_storage_attachments fk_rails_c3b3935057; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.active_storage_attachments
    ADD CONSTRAINT fk_rails_c3b3935057 FOREIGN KEY (blob_id) REFERENCES public.active_storage_blobs(id);


--
-- Name: debt_events fk_rails_c3bde9ea59; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debt_events
    ADD CONSTRAINT fk_rails_c3bde9ea59 FOREIGN KEY (entry_id) REFERENCES public.entries(id) ON DELETE SET NULL;


--
-- Name: investment_charges fk_rails_c839fd7986; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.investment_charges
    ADD CONSTRAINT fk_rails_c839fd7986 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: cash_counts fk_rails_c92dbe8467; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cash_counts
    ADD CONSTRAINT fk_rails_c92dbe8467 FOREIGN KEY (counted_by_id) REFERENCES public.users(id);


--
-- Name: bill_shares fk_rails_c9ec88b2ff; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_shares
    ADD CONSTRAINT fk_rails_c9ec88b2ff FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: debt_events fk_rails_ca34ee4cf6; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debt_events
    ADD CONSTRAINT fk_rails_ca34ee4cf6 FOREIGN KEY (actor_id) REFERENCES public.users(id);


--
-- Name: exchanges fk_rails_ca76d2ab29; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.exchanges
    ADD CONSTRAINT fk_rails_ca76d2ab29 FOREIGN KEY (from_envelope_id) REFERENCES public.envelopes(id);


--
-- Name: cash_ins fk_rails_cd1efbc117; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cash_ins
    ADD CONSTRAINT fk_rails_cd1efbc117 FOREIGN KEY (entry_id) REFERENCES public.entries(id) ON DELETE CASCADE;


--
-- Name: loan_instalments fk_rails_ced599be11; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_instalments
    ADD CONSTRAINT fk_rails_ced599be11 FOREIGN KEY (loan_id) REFERENCES public.loans(id) ON DELETE CASCADE;


--
-- Name: exchanges fk_rails_cf39527d03; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.exchanges
    ADD CONSTRAINT fk_rails_cf39527d03 FOREIGN KEY (entry_id) REFERENCES public.entries(id) ON DELETE CASCADE;


--
-- Name: spends fk_rails_d28fcc53ce; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.spends
    ADD CONSTRAINT fk_rails_d28fcc53ce FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: products fk_rails_d2abfa4c4a; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.products
    ADD CONSTRAINT fk_rails_d2abfa4c4a FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: mukando_swaps fk_rails_d6fde2a470; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_swaps
    ADD CONSTRAINT fk_rails_d6fde2a470 FOREIGN KEY (with_member_id) REFERENCES public.mukando_members(id);


--
-- Name: invitations fk_rails_d799c974a1; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invitations
    ADD CONSTRAINT fk_rails_d799c974a1 FOREIGN KEY (invited_by_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: charge_types fk_rails_d8986373c7; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.charge_types
    ADD CONSTRAINT fk_rails_d8986373c7 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: mukando_confirmations fk_rails_de71db8cd5; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_confirmations
    ADD CONSTRAINT fk_rails_de71db8cd5 FOREIGN KEY (member_id) REFERENCES public.mukando_members(id);


--
-- Name: loan_instalments fk_rails_deb78ddcc3; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_instalments
    ADD CONSTRAINT fk_rails_deb78ddcc3 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: mukando_loans fk_rails_deebbc221f; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_loans
    ADD CONSTRAINT fk_rails_deebbc221f FOREIGN KEY (group_id) REFERENCES public.mukando_groups(id) ON DELETE CASCADE;


--
-- Name: weekly_digests fk_rails_e0899d428e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_digests
    ADD CONSTRAINT fk_rails_e0899d428e FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: bill_occurrences fk_rails_e09772f0d1; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bill_occurrences
    ADD CONSTRAINT fk_rails_e09772f0d1 FOREIGN KEY (bill_id) REFERENCES public.bills(id) ON DELETE CASCADE;


--
-- Name: purchase_lines fk_rails_e2a790d293; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.purchase_lines
    ADD CONSTRAINT fk_rails_e2a790d293 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: funding_sources fk_rails_ecc83ca75a; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.funding_sources
    ADD CONSTRAINT fk_rails_ecc83ca75a FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: purchase_lines fk_rails_f0cc6ec9a8; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.purchase_lines
    ADD CONSTRAINT fk_rails_f0cc6ec9a8 FOREIGN KEY (entry_id) REFERENCES public.entries(id) ON DELETE CASCADE;


--
-- Name: mukando_invites fk_rails_f163e34c32; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_invites
    ADD CONSTRAINT fk_rails_f163e34c32 FOREIGN KEY (invited_by_member_id) REFERENCES public.mukando_members(id) ON DELETE CASCADE;


--
-- Name: loans fk_rails_f19bc514ad; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans
    ADD CONSTRAINT fk_rails_f19bc514ad FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: mukando_entries fk_rails_f1c0f3dab3; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_entries
    ADD CONSTRAINT fk_rails_f1c0f3dab3 FOREIGN KEY (recorded_by_member_id) REFERENCES public.mukando_members(id);


--
-- Name: grocery_lists fk_rails_f28be5ef50; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.grocery_lists
    ADD CONSTRAINT fk_rails_f28be5ef50 FOREIGN KEY (envelope_id) REFERENCES public.envelopes(id) ON DELETE SET NULL;


--
-- Name: mukando_cycles fk_rails_f364e337bd; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_cycles
    ADD CONSTRAINT fk_rails_f364e337bd FOREIGN KEY (group_id) REFERENCES public.mukando_groups(id) ON DELETE CASCADE;


--
-- Name: grocery_lists fk_rails_f5231a0eb9; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.grocery_lists
    ADD CONSTRAINT fk_rails_f5231a0eb9 FOREIGN KEY (created_by_id) REFERENCES public.users(id);


--
-- Name: mukando_swaps fk_rails_f5686f8def; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_swaps
    ADD CONSTRAINT fk_rails_f5686f8def FOREIGN KEY (cycle_id) REFERENCES public.mukando_cycles(id) ON DELETE CASCADE;


--
-- Name: mukando_turns fk_rails_f75d0f2435; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_turns
    ADD CONSTRAINT fk_rails_f75d0f2435 FOREIGN KEY (member_id) REFERENCES public.mukando_members(id);


--
-- Name: cash_ins fk_rails_f7f0cd11b0; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cash_ins
    ADD CONSTRAINT fk_rails_f7f0cd11b0 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: loan_events fk_rails_f99d1fb60f; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_events
    ADD CONSTRAINT fk_rails_f99d1fb60f FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: mukando_members fk_rails_fb7bca24a2; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mukando_members
    ADD CONSTRAINT fk_rails_fb7bca24a2 FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: postings postings_entry_household_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.postings
    ADD CONSTRAINT postings_entry_household_fk FOREIGN KEY (entry_id, household_id) REFERENCES public.entries(id, household_id) ON DELETE CASCADE;


--
-- PostgreSQL database dump complete
--

SET search_path TO "$user", public;

INSERT INTO "schema_migrations" (version) VALUES
('20261222090000'),
('20261221090000'),
('20261220110000'),
('20261220100000'),
('20261220091000'),
('20261220090000'),
('20261218100000'),
('20261215150000'),
('20261215140000'),
('20261215130000'),
('20261215090100'),
('20261215090000'),
('20261214150000'),
('20261214140000'),
('20261214130000'),
('20261214121000'),
('20261214120000'),
('20261214110000'),
('20261214100000'),
('20261214091000'),
('20261214090000'),
('20261211180000'),
('20261211170000'),
('20261211160000'),
('20261211150000'),
('20261211130000'),
('20261211120000'),
('20261203120000'),
('20261029130000'),
('20261029120000'),
('20261029100000'),
('20261029090000'),
('20261028210000'),
('20261028200000'),
('20261028190000'),
('20261028180000'),
('20261028160000'),
('20261027200000'),
('20261027120000'),
('20261020090000'),
('20261018120000'),
('20261014090000'),
('20261011190000'),
('20261010090000'),
('20261006080000'),
('20261005233000'),
('20261005232108'),
('20261004183500'),
('20261004162401'),
('20261004160722'),
('20261004160721'),
('20261004160720'),
('20261004160719'),
('20261004160718');

