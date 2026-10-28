SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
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
  total numeric;
BEGIN
  IF TG_OP = 'DELETE' THEN eid := OLD.entry_id; ELSE eid := NEW.entry_id; END IF;
  SELECT COALESCE(SUM(amount_cents), 0) INTO total FROM postings WHERE entry_id = eid;
  IF total <> 0 THEN
    RAISE EXCEPTION 'ledger imbalance: postings for entry % sum to %', eid, total
      USING ERRCODE = 'check_violation';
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
    updated_at timestamp(6) without time zone NOT NULL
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
    CONSTRAINT entries_kind CHECK (((kind)::text = ANY ((ARRAY['cash_in'::character varying, 'spend'::character varying, 'move'::character varying, 'settle'::character varying, 'adjustment'::character varying, 'loan'::character varying])::text[])))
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
    color character varying DEFAULT '#CDA772'::character varying NOT NULL,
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
-- Name: funding_sources; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.funding_sources (
    id bigint NOT NULL,
    household_id bigint NOT NULL,
    name character varying NOT NULL,
    archived_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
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
    updated_at timestamp(6) without time zone NOT NULL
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
    CONSTRAINT postings_account_type CHECK (((account_type)::text = ANY ((ARRAY['Envelope'::character varying, 'External'::character varying])::text[]))),
    CONSTRAINT postings_external_accounts CHECK ((((account_type)::text <> 'External'::text) OR ((account_id)::text = ANY ((ARRAY['income'::character varying, 'expense'::character varying, 'exchange_cost'::character varying, 'adjustment'::character varying, 'loans'::character varying])::text[]))))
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
    updated_at timestamp(6) without time zone NOT NULL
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
    table_style character varying DEFAULT 'scattered'::character varying NOT NULL,
    terms_version character varying,
    terms_accepted_at timestamp(6) without time zone,
    closure_requested_at timestamp(6) without time zone,
    news_opted_out_at timestamp(6) without time zone,
    former_member_of_id bigint,
    CONSTRAINT users_table_style CHECK (((table_style)::text = ANY ((ARRAY['scattered'::character varying, 'neat'::character varying, 'list'::character varying, 'groups'::character varying])::text[])))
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
-- Name: cash_counts id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cash_counts ALTER COLUMN id SET DEFAULT nextval('public.cash_counts_id_seq'::regclass);


--
-- Name: cash_ins id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cash_ins ALTER COLUMN id SET DEFAULT nextval('public.cash_ins_id_seq'::regclass);


--
-- Name: coach_messages id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coach_messages ALTER COLUMN id SET DEFAULT nextval('public.coach_messages_id_seq'::regclass);


--
-- Name: consents id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.consents ALTER COLUMN id SET DEFAULT nextval('public.consents_id_seq'::regclass);


--
-- Name: entries id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entries ALTER COLUMN id SET DEFAULT nextval('public.entries_id_seq'::regclass);


--
-- Name: envelope_groups id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.envelope_groups ALTER COLUMN id SET DEFAULT nextval('public.envelope_groups_id_seq'::regclass);


--
-- Name: envelopes id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.envelopes ALTER COLUMN id SET DEFAULT nextval('public.envelopes_id_seq'::regclass);


--
-- Name: funding_sources id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.funding_sources ALTER COLUMN id SET DEFAULT nextval('public.funding_sources_id_seq'::regclass);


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
-- Name: piggy_milestones id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.piggy_milestones ALTER COLUMN id SET DEFAULT nextval('public.piggy_milestones_id_seq'::regclass);


--
-- Name: postings id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.postings ALTER COLUMN id SET DEFAULT nextval('public.postings_id_seq'::regclass);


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
-- Name: weekly_digests id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_digests ALTER COLUMN id SET DEFAULT nextval('public.weekly_digests_id_seq'::regclass);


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
-- Name: coach_messages coach_messages_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coach_messages
    ADD CONSTRAINT coach_messages_pkey PRIMARY KEY (id);


--
-- Name: consents consents_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.consents
    ADD CONSTRAINT consents_pkey PRIMARY KEY (id);


--
-- Name: entries entries_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entries
    ADD CONSTRAINT entries_pkey PRIMARY KEY (id);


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
-- Name: funding_sources funding_sources_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.funding_sources
    ADD CONSTRAINT funding_sources_pkey PRIMARY KEY (id);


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
-- Name: weekly_digests weekly_digests_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_digests
    ADD CONSTRAINT weekly_digests_pkey PRIMARY KEY (id);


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
-- Name: index_consents_on_user_id_and_kind_and_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_consents_on_user_id_and_kind_and_id ON public.consents USING btree (user_id, kind, id);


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
-- Name: index_envelopes_one_piggy_per_household; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_envelopes_one_piggy_per_household ON public.envelopes USING btree (household_id) WHERE ((kind)::text = 'piggy'::text);


--
-- Name: index_funding_sources_on_household_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_funding_sources_on_household_id ON public.funding_sources USING btree (household_id);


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
-- Name: index_insights_on_household_id_and_period_start; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_insights_on_household_id_and_period_start ON public.insights USING btree (household_id, period_start);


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
-- Name: index_weekly_digests_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_weekly_digests_on_user_id ON public.weekly_digests USING btree (user_id);


--
-- Name: index_weekly_digests_once_per_week; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_weekly_digests_once_per_week ON public.weekly_digests USING btree (household_id, user_id, period_start);


--
-- Name: consents consents_no_update; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER consents_no_update BEFORE UPDATE ON public.consents FOR EACH ROW EXECUTE FUNCTION public.consents_append_only();


--
-- Name: postings postings_balanced; Type: TRIGGER; Schema: public; Owner: -
--

CREATE CONSTRAINT TRIGGER postings_balanced AFTER INSERT OR DELETE OR UPDATE ON public.postings DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION public.check_entry_balanced();


--
-- Name: envelopes envelopes_envelope_group_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.envelopes
    ADD CONSTRAINT envelopes_envelope_group_fk FOREIGN KEY (household_id, envelope_group_id) REFERENCES public.envelope_groups(household_id, id) ON DELETE SET NULL (envelope_group_id);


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
-- Name: spends fk_rails_0711250472; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.spends
    ADD CONSTRAINT fk_rails_0711250472 FOREIGN KEY (budget_envelope_id) REFERENCES public.envelopes(id);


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
-- Name: allowance_transfers fk_rails_131b244625; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.allowance_transfers
    ADD CONSTRAINT fk_rails_131b244625 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: receipt_scans fk_rails_20c3923189; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.receipt_scans
    ADD CONSTRAINT fk_rails_20c3923189 FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: cash_ins fk_rails_2386a2d9c2; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cash_ins
    ADD CONSTRAINT fk_rails_2386a2d9c2 FOREIGN KEY (funding_source_id) REFERENCES public.funding_sources(id);


--
-- Name: receipt_scan_items fk_rails_28db4ec700; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.receipt_scan_items
    ADD CONSTRAINT fk_rails_28db4ec700 FOREIGN KEY (receipt_scan_id) REFERENCES public.receipt_scans(id) ON DELETE CASCADE;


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
-- Name: cash_counts fk_rails_2ea89e9d41; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cash_counts
    ADD CONSTRAINT fk_rails_2ea89e9d41 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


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
-- Name: loans fk_rails_39af5cd4fe; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans
    ADD CONSTRAINT fk_rails_39af5cd4fe FOREIGN KEY (pocket_id) REFERENCES public.households(id) ON DELETE SET NULL;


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
-- Name: postings fk_rails_454e1978be; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.postings
    ADD CONSTRAINT fk_rails_454e1978be FOREIGN KEY (entry_id) REFERENCES public.entries(id) ON DELETE CASCADE;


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
-- Name: receipt_scan_items fk_rails_5a85b14565; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.receipt_scan_items
    ADD CONSTRAINT fk_rails_5a85b14565 FOREIGN KEY (envelope_id) REFERENCES public.envelopes(id) ON DELETE SET NULL;


--
-- Name: allowance_transfers fk_rails_5bea2bcefe; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.allowance_transfers
    ADD CONSTRAINT fk_rails_5bea2bcefe FOREIGN KEY (created_by_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: loans fk_rails_5d30e7aa4b; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans
    ADD CONSTRAINT fk_rails_5d30e7aa4b FOREIGN KEY (decided_by_id) REFERENCES public.users(id);


--
-- Name: loan_events fk_rails_5dd8f62a7f; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_events
    ADD CONSTRAINT fk_rails_5dd8f62a7f FOREIGN KEY (loan_id) REFERENCES public.loans(id) ON DELETE CASCADE;


--
-- Name: allowance_transfers fk_rails_622a40af98; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.allowance_transfers
    ADD CONSTRAINT fk_rails_622a40af98 FOREIGN KEY (pocket_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: allowance_transfers fk_rails_6304da5a11; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.allowance_transfers
    ADD CONSTRAINT fk_rails_6304da5a11 FOREIGN KEY (spend_entry_id) REFERENCES public.entries(id) ON DELETE CASCADE;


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
-- Name: sessions fk_rails_758836b4f0; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sessions
    ADD CONSTRAINT fk_rails_758836b4f0 FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: loans fk_rails_77a842a470; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans
    ADD CONSTRAINT fk_rails_77a842a470 FOREIGN KEY (requested_by_id) REFERENCES public.users(id);


--
-- Name: invitations fk_rails_7c90338b97; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invitations
    ADD CONSTRAINT fk_rails_7c90338b97 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: coach_messages fk_rails_8376f6bb18; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coach_messages
    ADD CONSTRAINT fk_rails_8376f6bb18 FOREIGN KEY (receipt_scan_id) REFERENCES public.receipt_scans(id) ON DELETE SET NULL;


--
-- Name: postings fk_rails_885fa72af8; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.postings
    ADD CONSTRAINT fk_rails_885fa72af8 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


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
-- Name: spends fk_rails_a23c76b196; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.spends
    ADD CONSTRAINT fk_rails_a23c76b196 FOREIGN KEY (cash_envelope_id) REFERENCES public.envelopes(id);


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
-- Name: weekly_digests fk_rails_b81375ba67; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_digests
    ADD CONSTRAINT fk_rails_b81375ba67 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: households fk_rails_bce0fdc98b; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.households
    ADD CONSTRAINT fk_rails_bce0fdc98b FOREIGN KEY (pocket_owner_id) REFERENCES public.users(id) ON DELETE CASCADE;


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
-- Name: cash_counts fk_rails_c92dbe8467; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cash_counts
    ADD CONSTRAINT fk_rails_c92dbe8467 FOREIGN KEY (counted_by_id) REFERENCES public.users(id);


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
-- Name: spends fk_rails_d28fcc53ce; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.spends
    ADD CONSTRAINT fk_rails_d28fcc53ce FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: invitations fk_rails_d799c974a1; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invitations
    ADD CONSTRAINT fk_rails_d799c974a1 FOREIGN KEY (invited_by_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: loan_instalments fk_rails_deb78ddcc3; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_instalments
    ADD CONSTRAINT fk_rails_deb78ddcc3 FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: weekly_digests fk_rails_e0899d428e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_digests
    ADD CONSTRAINT fk_rails_e0899d428e FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: funding_sources fk_rails_ecc83ca75a; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.funding_sources
    ADD CONSTRAINT fk_rails_ecc83ca75a FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


--
-- Name: loans fk_rails_f19bc514ad; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans
    ADD CONSTRAINT fk_rails_f19bc514ad FOREIGN KEY (household_id) REFERENCES public.households(id) ON DELETE CASCADE;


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
-- Name: postings postings_entry_household_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.postings
    ADD CONSTRAINT postings_entry_household_fk FOREIGN KEY (entry_id, household_id) REFERENCES public.entries(id, household_id) ON DELETE CASCADE;


--
-- PostgreSQL database dump complete
--

SET search_path TO "$user", public;

INSERT INTO "schema_migrations" (version) VALUES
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

