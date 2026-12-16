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
-- Name: btree_gist; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS btree_gist WITH SCHEMA public;


--
-- Name: EXTENSION btree_gist; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON EXTENSION btree_gist IS 'support for indexing common datatypes in GiST';


--
-- Name: telesub_audit_events_append_only(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.telesub_audit_events_append_only() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  RAISE EXCEPTION 'audit_events is append-only' USING ERRCODE = 'check_violation';
END;
$$;


--
-- Name: telesub_invoice_items_guard(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.telesub_invoice_items_guard() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE inv_status text;
BEGIN
  SELECT status INTO inv_status FROM invoices WHERE id = COALESCE(NEW.invoice_id, OLD.invoice_id);
  IF inv_status IS DISTINCT FROM 'draft' THEN
    RAISE EXCEPTION 'lines of issued invoice cannot change' USING ERRCODE = 'check_violation';
  END IF;
  RETURN COALESCE(NEW, OLD);
END;
$$;


--
-- Name: telesub_invoices_guard(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.telesub_invoices_guard() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'invoices cannot be deleted (invoice %)', OLD.id USING ERRCODE = 'check_violation';
  END IF;
  IF OLD.status <> 'draft' AND (
       NEW.subtotal_cents <> OLD.subtotal_cents OR NEW.discount_cents <> OLD.discount_cents
    OR NEW.adjustments_cents <> OLD.adjustments_cents OR NEW.total_cents <> OLD.total_cents
    OR NEW.number <> OLD.number OR NEW.period_start <> OLD.period_start OR NEW.period_end <> OLD.period_end
    OR NEW.customer_id <> OLD.customer_id OR NEW.subscription_id <> OLD.subscription_id
    OR NEW.issued_on <> OLD.issued_on OR NEW.due_on <> OLD.due_on) THEN
    RAISE EXCEPTION 'issued invoice % is immutable', OLD.id USING ERRCODE = 'check_violation';
  END IF;
  IF OLD.status IN ('paid','void') AND NEW.status <> OLD.status THEN
    RAISE EXCEPTION 'invoice % is final (%)', OLD.id, OLD.status USING ERRCODE = 'check_violation';
  END IF;
  RETURN NEW;
END;
$$;


--
-- Name: telesub_price_versions_immutable(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.telesub_price_versions_immutable() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    -- The application may pin its commercial date per transaction
    -- (SET LOCAL telesub.today) so tests with a frozen clock agree.
    IF OLD.starts_on <= COALESCE(NULLIF(current_setting('telesub.today', true), '')::date,
                                 (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN
      RAISE EXCEPTION 'price version % already took effect and cannot be deleted', OLD.id USING ERRCODE = 'check_violation';
    END IF;
    RETURN OLD;
  END IF;
  IF NEW.amount_cents <> OLD.amount_cents OR NEW.currency <> OLD.currency OR NEW.starts_on <> OLD.starts_on
     OR NEW.item_type <> OLD.item_type OR NEW.item_id <> OLD.item_id OR NEW.source <> OLD.source THEN
    RAISE EXCEPTION 'price version % is immutable; publish a new version instead', OLD.id USING ERRCODE = 'check_violation';
  END IF;
  RETURN NEW;
END;
$$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: additional_services; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.additional_services (
    id bigint NOT NULL,
    name character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    status character varying DEFAULT 'active'::character varying NOT NULL,
    archived_at timestamp(6) without time zone,
    lock_version integer DEFAULT 0 NOT NULL,
    description character varying,
    category character varying DEFAULT 'addon'::character varying NOT NULL,
    CONSTRAINT additional_services_category_check CHECK (((category)::text = ANY ((ARRAY['channel'::character varying, 'addon'::character varying])::text[]))),
    CONSTRAINT additional_services_name_length CHECK (((char_length((name)::text) >= 2) AND (char_length((name)::text) <= 120))),
    CONSTRAINT additional_services_status_check CHECK (((status)::text = ANY ((ARRAY['active'::character varying, 'archived'::character varying])::text[])))
);


--
-- Name: additional_services_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.additional_services_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: additional_services_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.additional_services_id_seq OWNED BY public.additional_services.id;


--
-- Name: app_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.app_settings (
    id bigint NOT NULL,
    invoice_due_days integer DEFAULT 5 NOT NULL,
    auto_suspend_enabled boolean DEFAULT false NOT NULL,
    suspension_grace_days integer DEFAULT 15 NOT NULL,
    billing_catch_up_limit integer DEFAULT 3 NOT NULL,
    updated_by_id bigint,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT app_settings_catch_up_range CHECK (((billing_catch_up_limit >= 1) AND (billing_catch_up_limit <= 24))),
    CONSTRAINT app_settings_due_days_range CHECK (((invoice_due_days >= 1) AND (invoice_due_days <= 60))),
    CONSTRAINT app_settings_grace_range CHECK (((suspension_grace_days >= 0) AND (suspension_grace_days <= 120))),
    CONSTRAINT app_settings_singleton CHECK ((id = 1))
);


--
-- Name: app_settings_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.app_settings_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: app_settings_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.app_settings_id_seq OWNED BY public.app_settings.id;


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
-- Name: audit_events; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.audit_events (
    id bigint NOT NULL,
    actor_id bigint,
    actor_role character varying,
    action character varying NOT NULL,
    target_type character varying,
    target_id bigint,
    request_id character varying,
    ip_address character varying,
    metadata jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


--
-- Name: audit_events_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.audit_events_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: audit_events_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.audit_events_id_seq OWNED BY public.audit_events.id;


--
-- Name: customers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.customers (
    id bigint NOT NULL,
    name character varying NOT NULL,
    email character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    age integer,
    birth_date date,
    status character varying DEFAULT 'active'::character varying NOT NULL,
    archived_at timestamp(6) without time zone,
    lock_version integer DEFAULT 0 NOT NULL,
    CONSTRAINT customers_age_check CHECK (((age IS NULL) OR ((age >= 18) AND (age <= 130)))),
    CONSTRAINT customers_age_or_birth_date CHECK (((age IS NOT NULL) OR (birth_date IS NOT NULL))),
    CONSTRAINT customers_email_format CHECK (((char_length((email)::text) <= 254) AND ((email)::text ~~ '%_@_%'::text))),
    CONSTRAINT customers_name_length CHECK (((char_length((name)::text) >= 2) AND (char_length((name)::text) <= 120))),
    CONSTRAINT customers_status_check CHECK (((status)::text = ANY ((ARRAY['active'::character varying, 'inactive'::character varying])::text[])))
);


--
-- Name: customers_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.customers_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: customers_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.customers_id_seq OWNED BY public.customers.id;


--
-- Name: discounts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.discounts (
    id bigint NOT NULL,
    code character varying NOT NULL,
    name character varying NOT NULL,
    kind character varying NOT NULL,
    percent_bp integer,
    amount_cents integer,
    scope_type character varying DEFAULT 'all'::character varying NOT NULL,
    scope_id bigint,
    starts_on date NOT NULL,
    ends_on date,
    status character varying DEFAULT 'active'::character varying NOT NULL,
    created_by_id bigint,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT discounts_code_format CHECK (((code)::text ~ '^[A-Za-z0-9_-]{3,40}$'::text)),
    CONSTRAINT discounts_interval_check CHECK (((ends_on IS NULL) OR (ends_on > starts_on))),
    CONSTRAINT discounts_kind_check CHECK (((kind)::text = ANY ((ARRAY['percent'::character varying, 'fixed'::character varying])::text[]))),
    CONSTRAINT discounts_scope_id_check CHECK ((((scope_type)::text = 'all'::text) = (scope_id IS NULL))),
    CONSTRAINT discounts_scope_type_check CHECK (((scope_type)::text = ANY ((ARRAY['all'::character varying, 'SubscriptionPlan'::character varying, 'Pack'::character varying, 'AdditionalService'::character varying])::text[]))),
    CONSTRAINT discounts_status_check CHECK (((status)::text = ANY ((ARRAY['active'::character varying, 'archived'::character varying])::text[]))),
    CONSTRAINT discounts_value_check CHECK (((((kind)::text = 'percent'::text) AND ((percent_bp >= 1) AND (percent_bp <= 10000)) AND (amount_cents IS NULL)) OR (((kind)::text = 'fixed'::text) AND ((amount_cents >= 1) AND (amount_cents <= 10000000)) AND (percent_bp IS NULL))))
);


--
-- Name: discounts_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.discounts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: discounts_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.discounts_id_seq OWNED BY public.discounts.id;


--
-- Name: idempotency_records; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.idempotency_records (
    id bigint NOT NULL,
    user_id bigint NOT NULL,
    operation character varying NOT NULL,
    key character varying NOT NULL,
    request_hash character varying NOT NULL,
    state character varying DEFAULT 'processing'::character varying NOT NULL,
    response_status integer,
    response_body jsonb,
    expires_at timestamp(6) without time zone NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT idempotency_records_key_length CHECK (((char_length((key)::text) >= 8) AND (char_length((key)::text) <= 128))),
    CONSTRAINT idempotency_records_state_check CHECK (((state)::text = ANY ((ARRAY['processing'::character varying, 'completed'::character varying])::text[])))
);


--
-- Name: idempotency_records_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.idempotency_records_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: idempotency_records_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.idempotency_records_id_seq OWNED BY public.idempotency_records.id;


--
-- Name: invoice_items; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.invoice_items (
    id bigint NOT NULL,
    invoice_id bigint NOT NULL,
    kind character varying NOT NULL,
    description character varying NOT NULL,
    amount_cents bigint NOT NULL,
    "position" integer NOT NULL,
    subscription_item_id bigint,
    discount_id bigint,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT invoice_items_kind_check CHECK (((kind)::text = ANY ((ARRAY['recurring'::character varying, 'discount'::character varying, 'adjustment'::character varying])::text[]))),
    CONSTRAINT invoice_items_sign_check CHECK (((((kind)::text = 'recurring'::text) AND (amount_cents >= 0)) OR (((kind)::text = 'discount'::text) AND (amount_cents <= 0)) OR ((kind)::text = 'adjustment'::text)))
);


--
-- Name: invoice_items_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.invoice_items_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: invoice_items_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.invoice_items_id_seq OWNED BY public.invoice_items.id;


--
-- Name: invoice_number_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.invoice_number_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: invoices; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.invoices (
    id bigint NOT NULL,
    number character varying NOT NULL,
    kind character varying DEFAULT 'recurring'::character varying NOT NULL,
    customer_id bigint NOT NULL,
    subscription_id bigint NOT NULL,
    period_index integer,
    period_start date NOT NULL,
    period_end date NOT NULL,
    issued_on date NOT NULL,
    due_on date NOT NULL,
    status character varying DEFAULT 'draft'::character varying NOT NULL,
    subtotal_cents bigint DEFAULT 0 NOT NULL,
    discount_cents bigint DEFAULT 0 NOT NULL,
    adjustments_cents bigint DEFAULT 0 NOT NULL,
    total_cents bigint DEFAULT 0 NOT NULL,
    currency character varying DEFAULT 'BRL'::character varying NOT NULL,
    paid_at timestamp(6) without time zone,
    voided_at timestamp(6) without time zone,
    void_reason character varying,
    voided_by_id bigint,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT invoices_amounts_check CHECK (((subtotal_cents >= 0) AND (discount_cents >= 0) AND (discount_cents <= subtotal_cents) AND (total_cents >= 0))),
    CONSTRAINT invoices_currency_check CHECK (((currency)::text = 'BRL'::text)),
    CONSTRAINT invoices_dates_check CHECK (((period_end > period_start) AND (due_on >= issued_on))),
    CONSTRAINT invoices_kind_check CHECK (((kind)::text = ANY ((ARRAY['recurring'::character varying, 'final'::character varying])::text[]))),
    CONSTRAINT invoices_paid_at_check CHECK ((((status)::text = 'paid'::text) = (paid_at IS NOT NULL))),
    CONSTRAINT invoices_period_index_check CHECK ((((kind)::text <> 'recurring'::text) OR (period_index IS NOT NULL))),
    CONSTRAINT invoices_status_check CHECK (((status)::text = ANY ((ARRAY['draft'::character varying, 'open'::character varying, 'paid'::character varying, 'void'::character varying])::text[]))),
    CONSTRAINT invoices_total_check CHECK ((total_cents = ((subtotal_cents - discount_cents) + adjustments_cents))),
    CONSTRAINT invoices_voided_at_check CHECK ((((status)::text = 'void'::text) = (voided_at IS NOT NULL)))
);


--
-- Name: invoices_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.invoices_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: invoices_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.invoices_id_seq OWNED BY public.invoices.id;


--
-- Name: migration_reconciliation_entries; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.migration_reconciliation_entries (
    id bigint NOT NULL,
    migration_name character varying NOT NULL,
    entity_type character varying NOT NULL,
    entity_id bigint,
    issue character varying NOT NULL,
    details jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


--
-- Name: migration_reconciliation_entries_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.migration_reconciliation_entries_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: migration_reconciliation_entries_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.migration_reconciliation_entries_id_seq OWNED BY public.migration_reconciliation_entries.id;


--
-- Name: notifications; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.notifications (
    id bigint NOT NULL,
    customer_id bigint NOT NULL,
    kind character varying NOT NULL,
    title character varying NOT NULL,
    body character varying NOT NULL,
    dedup_key character varying NOT NULL,
    data jsonb DEFAULT '{}'::jsonb NOT NULL,
    read_at timestamp(6) without time zone,
    emailed_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT notifications_kind_check CHECK (((kind)::text = ANY ((ARRAY['invoice_issued'::character varying, 'invoice_overdue'::character varying, 'payment_succeeded'::character varying, 'payment_failed'::character varying, 'subscription_changed'::character varying])::text[])))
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
-- Name: pack_version_services; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.pack_version_services (
    id bigint NOT NULL,
    pack_version_id bigint NOT NULL,
    additional_service_id bigint NOT NULL
);


--
-- Name: pack_version_services_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.pack_version_services_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: pack_version_services_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.pack_version_services_id_seq OWNED BY public.pack_version_services.id;


--
-- Name: pack_versions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.pack_versions (
    id bigint NOT NULL,
    pack_id bigint NOT NULL,
    version integer NOT NULL,
    starts_on date NOT NULL,
    ends_on date,
    created_by_id bigint,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT pack_versions_interval_check CHECK (((ends_on IS NULL) OR (ends_on > starts_on)))
);


--
-- Name: pack_versions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.pack_versions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: pack_versions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.pack_versions_id_seq OWNED BY public.pack_versions.id;


--
-- Name: packs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.packs (
    id bigint NOT NULL,
    name character varying NOT NULL,
    description character varying,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    status character varying DEFAULT 'active'::character varying NOT NULL,
    archived_at timestamp(6) without time zone,
    lock_version integer DEFAULT 0 NOT NULL,
    CONSTRAINT packs_name_length CHECK (((char_length((name)::text) >= 2) AND (char_length((name)::text) <= 120))),
    CONSTRAINT packs_status_check CHECK (((status)::text = ANY ((ARRAY['active'::character varying, 'archived'::character varying])::text[])))
);


--
-- Name: packs_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.packs_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: packs_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.packs_id_seq OWNED BY public.packs.id;


--
-- Name: payments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.payments (
    id bigint NOT NULL,
    invoice_id bigint NOT NULL,
    status character varying NOT NULL,
    amount_cents bigint NOT NULL,
    currency character varying DEFAULT 'BRL'::character varying NOT NULL,
    reference character varying NOT NULL,
    failure_reason character varying,
    processed_at timestamp(6) without time zone,
    actor_id bigint,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT payments_amount_check CHECK ((amount_cents > 0)),
    CONSTRAINT payments_currency_check CHECK (((currency)::text = 'BRL'::text)),
    CONSTRAINT payments_processed_at_check CHECK ((((status)::text = 'pending'::text) = (processed_at IS NULL))),
    CONSTRAINT payments_status_check CHECK (((status)::text = ANY ((ARRAY['pending'::character varying, 'succeeded'::character varying, 'failed'::character varying])::text[])))
);


--
-- Name: payments_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.payments_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: payments_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.payments_id_seq OWNED BY public.payments.id;


--
-- Name: price_versions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.price_versions (
    id bigint NOT NULL,
    item_type character varying NOT NULL,
    item_id bigint NOT NULL,
    amount_cents integer NOT NULL,
    currency character varying DEFAULT 'BRL'::character varying NOT NULL,
    starts_on date NOT NULL,
    ends_on date,
    source character varying DEFAULT 'catalog'::character varying NOT NULL,
    created_by_id bigint,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT price_versions_amount_range CHECK (((amount_cents >= 0) AND (amount_cents <= 10000000))),
    CONSTRAINT price_versions_currency_check CHECK (((currency)::text = 'BRL'::text)),
    CONSTRAINT price_versions_interval_check CHECK (((ends_on IS NULL) OR (ends_on > starts_on))),
    CONSTRAINT price_versions_item_type_check CHECK (((item_type)::text = ANY ((ARRAY['SubscriptionPlan'::character varying, 'Pack'::character varying, 'AdditionalService'::character varying])::text[]))),
    CONSTRAINT price_versions_source_check CHECK (((source)::text = ANY ((ARRAY['catalog'::character varying, 'legacy_migration'::character varying, 'seed'::character varying])::text[])))
);


--
-- Name: price_versions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.price_versions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: price_versions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.price_versions_id_seq OWNED BY public.price_versions.id;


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
    token_digest character varying NOT NULL,
    ip_address character varying,
    user_agent character varying,
    expires_at timestamp(6) without time zone NOT NULL,
    last_seen_at timestamp(6) without time zone NOT NULL,
    revoked_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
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
-- Name: solid_cache_entries; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.solid_cache_entries (
    id bigint NOT NULL,
    key bytea NOT NULL,
    value bytea NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    key_hash bigint NOT NULL,
    byte_size integer NOT NULL
);


--
-- Name: solid_cache_entries_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.solid_cache_entries_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: solid_cache_entries_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.solid_cache_entries_id_seq OWNED BY public.solid_cache_entries.id;


--
-- Name: solid_queue_blocked_executions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.solid_queue_blocked_executions (
    id bigint NOT NULL,
    job_id bigint NOT NULL,
    queue_name character varying NOT NULL,
    priority integer DEFAULT 0 NOT NULL,
    concurrency_key character varying NOT NULL,
    expires_at timestamp(6) without time zone NOT NULL,
    created_at timestamp(6) without time zone NOT NULL
);


--
-- Name: solid_queue_blocked_executions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.solid_queue_blocked_executions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: solid_queue_blocked_executions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.solid_queue_blocked_executions_id_seq OWNED BY public.solid_queue_blocked_executions.id;


--
-- Name: solid_queue_claimed_executions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.solid_queue_claimed_executions (
    id bigint NOT NULL,
    job_id bigint NOT NULL,
    process_id bigint,
    created_at timestamp(6) without time zone NOT NULL
);


--
-- Name: solid_queue_claimed_executions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.solid_queue_claimed_executions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: solid_queue_claimed_executions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.solid_queue_claimed_executions_id_seq OWNED BY public.solid_queue_claimed_executions.id;


--
-- Name: solid_queue_failed_executions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.solid_queue_failed_executions (
    id bigint NOT NULL,
    job_id bigint NOT NULL,
    error text,
    created_at timestamp(6) without time zone NOT NULL
);


--
-- Name: solid_queue_failed_executions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.solid_queue_failed_executions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: solid_queue_failed_executions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.solid_queue_failed_executions_id_seq OWNED BY public.solid_queue_failed_executions.id;


--
-- Name: solid_queue_jobs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.solid_queue_jobs (
    id bigint NOT NULL,
    queue_name character varying NOT NULL,
    class_name character varying NOT NULL,
    arguments text,
    priority integer DEFAULT 0 NOT NULL,
    active_job_id character varying,
    scheduled_at timestamp(6) without time zone,
    finished_at timestamp(6) without time zone,
    concurrency_key character varying,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: solid_queue_jobs_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.solid_queue_jobs_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: solid_queue_jobs_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.solid_queue_jobs_id_seq OWNED BY public.solid_queue_jobs.id;


--
-- Name: solid_queue_pauses; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.solid_queue_pauses (
    id bigint NOT NULL,
    queue_name character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL
);


--
-- Name: solid_queue_pauses_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.solid_queue_pauses_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: solid_queue_pauses_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.solid_queue_pauses_id_seq OWNED BY public.solid_queue_pauses.id;


--
-- Name: solid_queue_processes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.solid_queue_processes (
    id bigint NOT NULL,
    kind character varying NOT NULL,
    last_heartbeat_at timestamp(6) without time zone NOT NULL,
    supervisor_id bigint,
    pid integer NOT NULL,
    hostname character varying,
    metadata text,
    created_at timestamp(6) without time zone NOT NULL,
    name character varying NOT NULL
);


--
-- Name: solid_queue_processes_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.solid_queue_processes_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: solid_queue_processes_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.solid_queue_processes_id_seq OWNED BY public.solid_queue_processes.id;


--
-- Name: solid_queue_ready_executions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.solid_queue_ready_executions (
    id bigint NOT NULL,
    job_id bigint NOT NULL,
    queue_name character varying NOT NULL,
    priority integer DEFAULT 0 NOT NULL,
    created_at timestamp(6) without time zone NOT NULL
);


--
-- Name: solid_queue_ready_executions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.solid_queue_ready_executions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: solid_queue_ready_executions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.solid_queue_ready_executions_id_seq OWNED BY public.solid_queue_ready_executions.id;


--
-- Name: solid_queue_recurring_executions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.solid_queue_recurring_executions (
    id bigint NOT NULL,
    job_id bigint NOT NULL,
    task_key character varying NOT NULL,
    run_at timestamp(6) without time zone NOT NULL,
    created_at timestamp(6) without time zone NOT NULL
);


--
-- Name: solid_queue_recurring_executions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.solid_queue_recurring_executions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: solid_queue_recurring_executions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.solid_queue_recurring_executions_id_seq OWNED BY public.solid_queue_recurring_executions.id;


--
-- Name: solid_queue_recurring_tasks; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.solid_queue_recurring_tasks (
    id bigint NOT NULL,
    key character varying NOT NULL,
    schedule character varying NOT NULL,
    command character varying(2048),
    class_name character varying,
    arguments text,
    queue_name character varying,
    priority integer DEFAULT 0,
    static boolean DEFAULT true NOT NULL,
    description text,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: solid_queue_recurring_tasks_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.solid_queue_recurring_tasks_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: solid_queue_recurring_tasks_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.solid_queue_recurring_tasks_id_seq OWNED BY public.solid_queue_recurring_tasks.id;


--
-- Name: solid_queue_scheduled_executions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.solid_queue_scheduled_executions (
    id bigint NOT NULL,
    job_id bigint NOT NULL,
    queue_name character varying NOT NULL,
    priority integer DEFAULT 0 NOT NULL,
    scheduled_at timestamp(6) without time zone NOT NULL,
    created_at timestamp(6) without time zone NOT NULL
);


--
-- Name: solid_queue_scheduled_executions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.solid_queue_scheduled_executions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: solid_queue_scheduled_executions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.solid_queue_scheduled_executions_id_seq OWNED BY public.solid_queue_scheduled_executions.id;


--
-- Name: solid_queue_semaphores; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.solid_queue_semaphores (
    id bigint NOT NULL,
    key character varying NOT NULL,
    value integer DEFAULT 1 NOT NULL,
    expires_at timestamp(6) without time zone NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: solid_queue_semaphores_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.solid_queue_semaphores_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: solid_queue_semaphores_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.solid_queue_semaphores_id_seq OWNED BY public.solid_queue_semaphores.id;


--
-- Name: subscription_adjustments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.subscription_adjustments (
    id bigint NOT NULL,
    subscription_id bigint NOT NULL,
    subscription_change_id bigint,
    invoice_id bigint,
    invoice_item_id bigint,
    kind character varying NOT NULL,
    description character varying NOT NULL,
    amount_cents bigint NOT NULL,
    effective_on date NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT subscription_adjustments_kind_check CHECK (((kind)::text = ANY ((ARRAY['proration_charge'::character varying, 'proration_credit'::character varying, 'credit_carryover'::character varying])::text[]))),
    CONSTRAINT subscription_adjustments_sign_check CHECK (((((kind)::text = 'proration_charge'::text) AND (amount_cents > 0)) OR (((kind)::text = ANY ((ARRAY['proration_credit'::character varying, 'credit_carryover'::character varying])::text[])) AND (amount_cents < 0))))
);


--
-- Name: subscription_adjustments_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.subscription_adjustments_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: subscription_adjustments_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.subscription_adjustments_id_seq OWNED BY public.subscription_adjustments.id;


--
-- Name: subscription_changes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.subscription_changes (
    id bigint NOT NULL,
    subscription_id bigint NOT NULL,
    action character varying NOT NULL,
    status character varying DEFAULT 'applied'::character varying NOT NULL,
    effective_on date NOT NULL,
    payload jsonb DEFAULT '{}'::jsonb NOT NULL,
    reason character varying,
    actor_id bigint,
    applied_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT subscription_changes_action_check CHECK (((action)::text = ANY ((ARRAY['create'::character varying, 'activate'::character varying, 'change'::character varying, 'suspend'::character varying, 'reactivate'::character varying, 'cancel'::character varying, 'schedule_change'::character varying, 'schedule_cancel'::character varying, 'discard_scheduled'::character varying, 'migrate'::character varying])::text[]))),
    CONSTRAINT subscription_changes_status_check CHECK (((status)::text = ANY ((ARRAY['applied'::character varying, 'scheduled'::character varying, 'discarded'::character varying])::text[])))
);


--
-- Name: subscription_changes_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.subscription_changes_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: subscription_changes_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.subscription_changes_id_seq OWNED BY public.subscription_changes.id;


--
-- Name: subscription_items; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.subscription_items (
    id bigint NOT NULL,
    subscription_id bigint NOT NULL,
    kind character varying NOT NULL,
    subscription_plan_id bigint,
    pack_id bigint,
    additional_service_id bigint,
    price_version_id bigint,
    pack_version_id bigint,
    description character varying NOT NULL,
    unit_price_cents integer NOT NULL,
    currency character varying DEFAULT 'BRL'::character varying NOT NULL,
    included_services jsonb DEFAULT '[]'::jsonb NOT NULL,
    starts_on date NOT NULL,
    ends_on date,
    price_source character varying DEFAULT 'catalog'::character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT subscription_items_currency_check CHECK (((currency)::text = 'BRL'::text)),
    CONSTRAINT subscription_items_interval_check CHECK (((ends_on IS NULL) OR (ends_on >= starts_on))),
    CONSTRAINT subscription_items_kind_check CHECK (((kind)::text = ANY ((ARRAY['plan'::character varying, 'pack'::character varying, 'extra'::character varying])::text[]))),
    CONSTRAINT subscription_items_price_range CHECK (((unit_price_cents >= 0) AND (unit_price_cents <= 10000000))),
    CONSTRAINT subscription_items_price_source_check CHECK (((price_source)::text = ANY ((ARRAY['catalog'::character varying, 'legacy_migration'::character varying])::text[]))),
    CONSTRAINT subscription_items_reference_check CHECK (((((kind)::text = 'plan'::text) AND (subscription_plan_id IS NOT NULL) AND (pack_id IS NULL) AND (additional_service_id IS NULL)) OR (((kind)::text = 'pack'::text) AND (pack_id IS NOT NULL) AND (subscription_plan_id IS NULL) AND (additional_service_id IS NULL)) OR (((kind)::text = 'extra'::text) AND (additional_service_id IS NOT NULL) AND (subscription_plan_id IS NULL) AND (pack_id IS NULL))))
);


--
-- Name: subscription_items_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.subscription_items_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: subscription_items_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.subscription_items_id_seq OWNED BY public.subscription_items.id;


--
-- Name: subscription_plans; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.subscription_plans (
    id bigint NOT NULL,
    name character varying NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    status character varying DEFAULT 'active'::character varying NOT NULL,
    archived_at timestamp(6) without time zone,
    lock_version integer DEFAULT 0 NOT NULL,
    description character varying,
    CONSTRAINT subscription_plans_name_length CHECK (((char_length((name)::text) >= 2) AND (char_length((name)::text) <= 120))),
    CONSTRAINT subscription_plans_status_check CHECK (((status)::text = ANY ((ARRAY['active'::character varying, 'archived'::character varying])::text[])))
);


--
-- Name: subscription_plans_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.subscription_plans_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: subscription_plans_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.subscription_plans_id_seq OWNED BY public.subscription_plans.id;


--
-- Name: subscriptions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.subscriptions (
    id bigint NOT NULL,
    customer_id bigint NOT NULL,
    pack_id bigint,
    subscription_plan_id bigint,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    status character varying DEFAULT 'pending'::character varying NOT NULL,
    anchor_on date,
    current_period_index integer,
    current_period_start date,
    current_period_end date,
    activated_on date,
    suspended_on date,
    suspension_reason character varying,
    canceled_on date,
    cancellation_reason character varying,
    discount_id bigint,
    legacy_total_cents integer,
    legacy_migrated boolean DEFAULT false NOT NULL,
    lock_version integer DEFAULT 0 NOT NULL,
    created_by_id bigint,
    CONSTRAINT subscriptions_activation_fields CHECK ((((status)::text = 'pending'::text) OR (((status)::text = 'canceled'::text) AND (activated_on IS NULL)) OR ((anchor_on IS NOT NULL) AND (activated_on IS NOT NULL) AND (current_period_start IS NOT NULL) AND (current_period_end IS NOT NULL) AND (current_period_index IS NOT NULL)))),
    CONSTRAINT subscriptions_canceled_on_check CHECK ((((status)::text = 'canceled'::text) = (canceled_on IS NOT NULL))),
    CONSTRAINT subscriptions_period_check CHECK (((current_period_end IS NULL) OR (current_period_end > current_period_start))),
    CONSTRAINT subscriptions_plan_xor_pack CHECK ((num_nonnulls(subscription_plan_id, pack_id) = 1)),
    CONSTRAINT subscriptions_status_check CHECK (((status)::text = ANY ((ARRAY['pending'::character varying, 'active'::character varying, 'suspended'::character varying, 'canceled'::character varying])::text[]))),
    CONSTRAINT subscriptions_suspended_on_check CHECK ((((status)::text = 'suspended'::text) = (suspended_on IS NOT NULL)))
);


--
-- Name: subscriptions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.subscriptions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: subscriptions_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.subscriptions_id_seq OWNED BY public.subscriptions.id;


--
-- Name: users; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.users (
    id bigint NOT NULL,
    name character varying NOT NULL,
    email character varying NOT NULL,
    password_digest character varying NOT NULL,
    role character varying NOT NULL,
    customer_id bigint,
    status character varying DEFAULT 'active'::character varying NOT NULL,
    last_login_at timestamp(6) without time zone,
    password_changed_at timestamp(6) without time zone,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT users_customer_link_check CHECK ((((role)::text = 'customer'::text) = (customer_id IS NOT NULL))),
    CONSTRAINT users_role_check CHECK (((role)::text = ANY ((ARRAY['admin'::character varying, 'attendant'::character varying, 'customer'::character varying])::text[]))),
    CONSTRAINT users_status_check CHECK (((status)::text = ANY ((ARRAY['active'::character varying, 'disabled'::character varying])::text[])))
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
-- Name: additional_services id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.additional_services ALTER COLUMN id SET DEFAULT nextval('public.additional_services_id_seq'::regclass);


--
-- Name: app_settings id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.app_settings ALTER COLUMN id SET DEFAULT nextval('public.app_settings_id_seq'::regclass);


--
-- Name: audit_events id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.audit_events ALTER COLUMN id SET DEFAULT nextval('public.audit_events_id_seq'::regclass);


--
-- Name: customers id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.customers ALTER COLUMN id SET DEFAULT nextval('public.customers_id_seq'::regclass);


--
-- Name: discounts id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.discounts ALTER COLUMN id SET DEFAULT nextval('public.discounts_id_seq'::regclass);


--
-- Name: idempotency_records id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.idempotency_records ALTER COLUMN id SET DEFAULT nextval('public.idempotency_records_id_seq'::regclass);


--
-- Name: invoice_items id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invoice_items ALTER COLUMN id SET DEFAULT nextval('public.invoice_items_id_seq'::regclass);


--
-- Name: invoices id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invoices ALTER COLUMN id SET DEFAULT nextval('public.invoices_id_seq'::regclass);


--
-- Name: migration_reconciliation_entries id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.migration_reconciliation_entries ALTER COLUMN id SET DEFAULT nextval('public.migration_reconciliation_entries_id_seq'::regclass);


--
-- Name: notifications id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notifications ALTER COLUMN id SET DEFAULT nextval('public.notifications_id_seq'::regclass);


--
-- Name: pack_version_services id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pack_version_services ALTER COLUMN id SET DEFAULT nextval('public.pack_version_services_id_seq'::regclass);


--
-- Name: pack_versions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pack_versions ALTER COLUMN id SET DEFAULT nextval('public.pack_versions_id_seq'::regclass);


--
-- Name: packs id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.packs ALTER COLUMN id SET DEFAULT nextval('public.packs_id_seq'::regclass);


--
-- Name: payments id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.payments ALTER COLUMN id SET DEFAULT nextval('public.payments_id_seq'::regclass);


--
-- Name: price_versions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.price_versions ALTER COLUMN id SET DEFAULT nextval('public.price_versions_id_seq'::regclass);


--
-- Name: sessions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sessions ALTER COLUMN id SET DEFAULT nextval('public.sessions_id_seq'::regclass);


--
-- Name: solid_cache_entries id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_cache_entries ALTER COLUMN id SET DEFAULT nextval('public.solid_cache_entries_id_seq'::regclass);


--
-- Name: solid_queue_blocked_executions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_blocked_executions ALTER COLUMN id SET DEFAULT nextval('public.solid_queue_blocked_executions_id_seq'::regclass);


--
-- Name: solid_queue_claimed_executions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_claimed_executions ALTER COLUMN id SET DEFAULT nextval('public.solid_queue_claimed_executions_id_seq'::regclass);


--
-- Name: solid_queue_failed_executions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_failed_executions ALTER COLUMN id SET DEFAULT nextval('public.solid_queue_failed_executions_id_seq'::regclass);


--
-- Name: solid_queue_jobs id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_jobs ALTER COLUMN id SET DEFAULT nextval('public.solid_queue_jobs_id_seq'::regclass);


--
-- Name: solid_queue_pauses id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_pauses ALTER COLUMN id SET DEFAULT nextval('public.solid_queue_pauses_id_seq'::regclass);


--
-- Name: solid_queue_processes id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_processes ALTER COLUMN id SET DEFAULT nextval('public.solid_queue_processes_id_seq'::regclass);


--
-- Name: solid_queue_ready_executions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_ready_executions ALTER COLUMN id SET DEFAULT nextval('public.solid_queue_ready_executions_id_seq'::regclass);


--
-- Name: solid_queue_recurring_executions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_recurring_executions ALTER COLUMN id SET DEFAULT nextval('public.solid_queue_recurring_executions_id_seq'::regclass);


--
-- Name: solid_queue_recurring_tasks id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_recurring_tasks ALTER COLUMN id SET DEFAULT nextval('public.solid_queue_recurring_tasks_id_seq'::regclass);


--
-- Name: solid_queue_scheduled_executions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_scheduled_executions ALTER COLUMN id SET DEFAULT nextval('public.solid_queue_scheduled_executions_id_seq'::regclass);


--
-- Name: solid_queue_semaphores id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_semaphores ALTER COLUMN id SET DEFAULT nextval('public.solid_queue_semaphores_id_seq'::regclass);


--
-- Name: subscription_adjustments id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscription_adjustments ALTER COLUMN id SET DEFAULT nextval('public.subscription_adjustments_id_seq'::regclass);


--
-- Name: subscription_changes id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscription_changes ALTER COLUMN id SET DEFAULT nextval('public.subscription_changes_id_seq'::regclass);


--
-- Name: subscription_items id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscription_items ALTER COLUMN id SET DEFAULT nextval('public.subscription_items_id_seq'::regclass);


--
-- Name: subscription_plans id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscription_plans ALTER COLUMN id SET DEFAULT nextval('public.subscription_plans_id_seq'::regclass);


--
-- Name: subscriptions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscriptions ALTER COLUMN id SET DEFAULT nextval('public.subscriptions_id_seq'::regclass);


--
-- Name: users id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users ALTER COLUMN id SET DEFAULT nextval('public.users_id_seq'::regclass);


--
-- Name: additional_services additional_services_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.additional_services
    ADD CONSTRAINT additional_services_pkey PRIMARY KEY (id);


--
-- Name: app_settings app_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.app_settings
    ADD CONSTRAINT app_settings_pkey PRIMARY KEY (id);


--
-- Name: ar_internal_metadata ar_internal_metadata_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ar_internal_metadata
    ADD CONSTRAINT ar_internal_metadata_pkey PRIMARY KEY (key);


--
-- Name: audit_events audit_events_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.audit_events
    ADD CONSTRAINT audit_events_pkey PRIMARY KEY (id);


--
-- Name: customers customers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.customers
    ADD CONSTRAINT customers_pkey PRIMARY KEY (id);


--
-- Name: discounts discounts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.discounts
    ADD CONSTRAINT discounts_pkey PRIMARY KEY (id);


--
-- Name: idempotency_records idempotency_records_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.idempotency_records
    ADD CONSTRAINT idempotency_records_pkey PRIMARY KEY (id);


--
-- Name: invoice_items invoice_items_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invoice_items
    ADD CONSTRAINT invoice_items_pkey PRIMARY KEY (id);


--
-- Name: invoices invoices_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invoices
    ADD CONSTRAINT invoices_pkey PRIMARY KEY (id);


--
-- Name: migration_reconciliation_entries migration_reconciliation_entries_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.migration_reconciliation_entries
    ADD CONSTRAINT migration_reconciliation_entries_pkey PRIMARY KEY (id);


--
-- Name: notifications notifications_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notifications
    ADD CONSTRAINT notifications_pkey PRIMARY KEY (id);


--
-- Name: pack_version_services pack_version_services_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pack_version_services
    ADD CONSTRAINT pack_version_services_pkey PRIMARY KEY (id);


--
-- Name: pack_versions pack_versions_no_overlap; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pack_versions
    ADD CONSTRAINT pack_versions_no_overlap EXCLUDE USING gist (pack_id WITH =, daterange(starts_on, ends_on, '[)'::text) WITH &&);


--
-- Name: pack_versions pack_versions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pack_versions
    ADD CONSTRAINT pack_versions_pkey PRIMARY KEY (id);


--
-- Name: packs packs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.packs
    ADD CONSTRAINT packs_pkey PRIMARY KEY (id);


--
-- Name: payments payments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_pkey PRIMARY KEY (id);


--
-- Name: price_versions price_versions_no_overlap; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.price_versions
    ADD CONSTRAINT price_versions_no_overlap EXCLUDE USING gist (item_type WITH =, item_id WITH =, daterange(starts_on, ends_on, '[)'::text) WITH &&);


--
-- Name: price_versions price_versions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.price_versions
    ADD CONSTRAINT price_versions_pkey PRIMARY KEY (id);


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
-- Name: solid_cache_entries solid_cache_entries_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_cache_entries
    ADD CONSTRAINT solid_cache_entries_pkey PRIMARY KEY (id);


--
-- Name: solid_queue_blocked_executions solid_queue_blocked_executions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_blocked_executions
    ADD CONSTRAINT solid_queue_blocked_executions_pkey PRIMARY KEY (id);


--
-- Name: solid_queue_claimed_executions solid_queue_claimed_executions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_claimed_executions
    ADD CONSTRAINT solid_queue_claimed_executions_pkey PRIMARY KEY (id);


--
-- Name: solid_queue_failed_executions solid_queue_failed_executions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_failed_executions
    ADD CONSTRAINT solid_queue_failed_executions_pkey PRIMARY KEY (id);


--
-- Name: solid_queue_jobs solid_queue_jobs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_jobs
    ADD CONSTRAINT solid_queue_jobs_pkey PRIMARY KEY (id);


--
-- Name: solid_queue_pauses solid_queue_pauses_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_pauses
    ADD CONSTRAINT solid_queue_pauses_pkey PRIMARY KEY (id);


--
-- Name: solid_queue_processes solid_queue_processes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_processes
    ADD CONSTRAINT solid_queue_processes_pkey PRIMARY KEY (id);


--
-- Name: solid_queue_ready_executions solid_queue_ready_executions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_ready_executions
    ADD CONSTRAINT solid_queue_ready_executions_pkey PRIMARY KEY (id);


--
-- Name: solid_queue_recurring_executions solid_queue_recurring_executions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_recurring_executions
    ADD CONSTRAINT solid_queue_recurring_executions_pkey PRIMARY KEY (id);


--
-- Name: solid_queue_recurring_tasks solid_queue_recurring_tasks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_recurring_tasks
    ADD CONSTRAINT solid_queue_recurring_tasks_pkey PRIMARY KEY (id);


--
-- Name: solid_queue_scheduled_executions solid_queue_scheduled_executions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_scheduled_executions
    ADD CONSTRAINT solid_queue_scheduled_executions_pkey PRIMARY KEY (id);


--
-- Name: solid_queue_semaphores solid_queue_semaphores_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_semaphores
    ADD CONSTRAINT solid_queue_semaphores_pkey PRIMARY KEY (id);


--
-- Name: subscription_adjustments subscription_adjustments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscription_adjustments
    ADD CONSTRAINT subscription_adjustments_pkey PRIMARY KEY (id);


--
-- Name: subscription_changes subscription_changes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscription_changes
    ADD CONSTRAINT subscription_changes_pkey PRIMARY KEY (id);


--
-- Name: subscription_items subscription_items_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscription_items
    ADD CONSTRAINT subscription_items_pkey PRIMARY KEY (id);


--
-- Name: subscription_plans subscription_plans_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscription_plans
    ADD CONSTRAINT subscription_plans_pkey PRIMARY KEY (id);


--
-- Name: subscriptions subscriptions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscriptions
    ADD CONSTRAINT subscriptions_pkey PRIMARY KEY (id);


--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (id);


--
-- Name: idx_on_entity_type_entity_id_cd287c3a48; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_on_entity_type_entity_id_cd287c3a48 ON public.migration_reconciliation_entries USING btree (entity_type, entity_id);


--
-- Name: index_additional_services_on_lower_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_additional_services_on_lower_name ON public.additional_services USING btree (lower((name)::text));


--
-- Name: index_app_settings_on_updated_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_app_settings_on_updated_by_id ON public.app_settings USING btree (updated_by_id);


--
-- Name: index_audit_events_on_action; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_audit_events_on_action ON public.audit_events USING btree (action);


--
-- Name: index_audit_events_on_actor_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_audit_events_on_actor_id ON public.audit_events USING btree (actor_id);


--
-- Name: index_audit_events_on_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_audit_events_on_created_at ON public.audit_events USING btree (created_at);


--
-- Name: index_audit_events_on_target_type_and_target_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_audit_events_on_target_type_and_target_id ON public.audit_events USING btree (target_type, target_id);


--
-- Name: index_customers_on_lower_email; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_customers_on_lower_email ON public.customers USING btree (lower((email)::text));


--
-- Name: index_customers_on_lower_name; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_customers_on_lower_name ON public.customers USING btree (lower((name)::text) text_pattern_ops);


--
-- Name: index_customers_on_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_customers_on_status ON public.customers USING btree (status);


--
-- Name: index_discounts_on_created_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_discounts_on_created_by_id ON public.discounts USING btree (created_by_id);


--
-- Name: index_discounts_on_lower_code; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_discounts_on_lower_code ON public.discounts USING btree (lower((code)::text));


--
-- Name: index_idempotency_records_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_idempotency_records_on_expires_at ON public.idempotency_records USING btree (expires_at);


--
-- Name: index_idempotency_records_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_idempotency_records_on_user_id ON public.idempotency_records USING btree (user_id);


--
-- Name: index_idempotency_records_scope; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_idempotency_records_scope ON public.idempotency_records USING btree (user_id, operation, key);


--
-- Name: index_invoice_items_on_discount_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_invoice_items_on_discount_id ON public.invoice_items USING btree (discount_id);


--
-- Name: index_invoice_items_on_invoice_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_invoice_items_on_invoice_id ON public.invoice_items USING btree (invoice_id);


--
-- Name: index_invoice_items_on_invoice_id_and_position; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_invoice_items_on_invoice_id_and_position ON public.invoice_items USING btree (invoice_id, "position");


--
-- Name: index_invoice_items_on_subscription_item_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_invoice_items_on_subscription_item_id ON public.invoice_items USING btree (subscription_item_id);


--
-- Name: index_invoices_on_customer_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_invoices_on_customer_id ON public.invoices USING btree (customer_id);


--
-- Name: index_invoices_on_issued_on; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_invoices_on_issued_on ON public.invoices USING btree (issued_on);


--
-- Name: index_invoices_on_number; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_invoices_on_number ON public.invoices USING btree (number);


--
-- Name: index_invoices_on_status_and_due_on; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_invoices_on_status_and_due_on ON public.invoices USING btree (status, due_on);


--
-- Name: index_invoices_on_subscription_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_invoices_on_subscription_id ON public.invoices USING btree (subscription_id);


--
-- Name: index_invoices_on_voided_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_invoices_on_voided_by_id ON public.invoices USING btree (voided_by_id);


--
-- Name: index_invoices_one_final; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_invoices_one_final ON public.invoices USING btree (subscription_id) WHERE ((kind)::text = 'final'::text);


--
-- Name: index_invoices_one_per_cycle; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_invoices_one_per_cycle ON public.invoices USING btree (subscription_id, period_start) WHERE ((kind)::text = 'recurring'::text);


--
-- Name: index_notifications_on_customer_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_notifications_on_customer_id ON public.notifications USING btree (customer_id);


--
-- Name: index_notifications_on_customer_id_and_created_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_notifications_on_customer_id_and_created_at ON public.notifications USING btree (customer_id, created_at);


--
-- Name: index_notifications_on_dedup_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_notifications_on_dedup_key ON public.notifications USING btree (dedup_key);


--
-- Name: index_pack_version_services_on_additional_service_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_pack_version_services_on_additional_service_id ON public.pack_version_services USING btree (additional_service_id);


--
-- Name: index_pack_version_services_on_pack_version_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_pack_version_services_on_pack_version_id ON public.pack_version_services USING btree (pack_version_id);


--
-- Name: index_pack_version_services_unique; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_pack_version_services_unique ON public.pack_version_services USING btree (pack_version_id, additional_service_id);


--
-- Name: index_pack_versions_on_created_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_pack_versions_on_created_by_id ON public.pack_versions USING btree (created_by_id);


--
-- Name: index_pack_versions_on_pack_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_pack_versions_on_pack_id ON public.pack_versions USING btree (pack_id);


--
-- Name: index_pack_versions_on_pack_id_and_version; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_pack_versions_on_pack_id_and_version ON public.pack_versions USING btree (pack_id, version);


--
-- Name: index_packs_on_lower_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_packs_on_lower_name ON public.packs USING btree (lower((name)::text));


--
-- Name: index_payments_on_actor_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_payments_on_actor_id ON public.payments USING btree (actor_id);


--
-- Name: index_payments_on_invoice_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_payments_on_invoice_id ON public.payments USING btree (invoice_id);


--
-- Name: index_payments_on_processed_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_payments_on_processed_at ON public.payments USING btree (processed_at);


--
-- Name: index_payments_on_reference; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_payments_on_reference ON public.payments USING btree (reference);


--
-- Name: index_payments_one_pending_per_invoice; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_payments_one_pending_per_invoice ON public.payments USING btree (invoice_id) WHERE ((status)::text = 'pending'::text);


--
-- Name: index_payments_one_success_per_invoice; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_payments_one_success_per_invoice ON public.payments USING btree (invoice_id) WHERE ((status)::text = 'succeeded'::text);


--
-- Name: index_price_versions_on_created_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_price_versions_on_created_by_id ON public.price_versions USING btree (created_by_id);


--
-- Name: index_price_versions_on_item_type_and_item_id_and_starts_on; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_price_versions_on_item_type_and_item_id_and_starts_on ON public.price_versions USING btree (item_type, item_id, starts_on);


--
-- Name: index_sessions_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_sessions_on_expires_at ON public.sessions USING btree (expires_at);


--
-- Name: index_sessions_on_token_digest; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_sessions_on_token_digest ON public.sessions USING btree (token_digest);


--
-- Name: index_sessions_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_sessions_on_user_id ON public.sessions USING btree (user_id);


--
-- Name: index_solid_cache_entries_on_byte_size; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_solid_cache_entries_on_byte_size ON public.solid_cache_entries USING btree (byte_size);


--
-- Name: index_solid_cache_entries_on_key_hash; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_solid_cache_entries_on_key_hash ON public.solid_cache_entries USING btree (key_hash);


--
-- Name: index_solid_cache_entries_on_key_hash_and_byte_size; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_solid_cache_entries_on_key_hash_and_byte_size ON public.solid_cache_entries USING btree (key_hash, byte_size);


--
-- Name: index_solid_queue_blocked_executions_for_maintenance; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_solid_queue_blocked_executions_for_maintenance ON public.solid_queue_blocked_executions USING btree (expires_at, concurrency_key);


--
-- Name: index_solid_queue_blocked_executions_for_release; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_solid_queue_blocked_executions_for_release ON public.solid_queue_blocked_executions USING btree (concurrency_key, priority, job_id);


--
-- Name: index_solid_queue_blocked_executions_on_job_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_solid_queue_blocked_executions_on_job_id ON public.solid_queue_blocked_executions USING btree (job_id);


--
-- Name: index_solid_queue_claimed_executions_on_job_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_solid_queue_claimed_executions_on_job_id ON public.solid_queue_claimed_executions USING btree (job_id);


--
-- Name: index_solid_queue_claimed_executions_on_process_id_and_job_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_solid_queue_claimed_executions_on_process_id_and_job_id ON public.solid_queue_claimed_executions USING btree (process_id, job_id);


--
-- Name: index_solid_queue_dispatch_all; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_solid_queue_dispatch_all ON public.solid_queue_scheduled_executions USING btree (scheduled_at, priority, job_id);


--
-- Name: index_solid_queue_failed_executions_on_job_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_solid_queue_failed_executions_on_job_id ON public.solid_queue_failed_executions USING btree (job_id);


--
-- Name: index_solid_queue_jobs_for_alerting; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_solid_queue_jobs_for_alerting ON public.solid_queue_jobs USING btree (scheduled_at, finished_at);


--
-- Name: index_solid_queue_jobs_for_filtering; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_solid_queue_jobs_for_filtering ON public.solid_queue_jobs USING btree (queue_name, finished_at);


--
-- Name: index_solid_queue_jobs_on_active_job_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_solid_queue_jobs_on_active_job_id ON public.solid_queue_jobs USING btree (active_job_id);


--
-- Name: index_solid_queue_jobs_on_class_name; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_solid_queue_jobs_on_class_name ON public.solid_queue_jobs USING btree (class_name);


--
-- Name: index_solid_queue_jobs_on_finished_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_solid_queue_jobs_on_finished_at ON public.solid_queue_jobs USING btree (finished_at);


--
-- Name: index_solid_queue_pauses_on_queue_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_solid_queue_pauses_on_queue_name ON public.solid_queue_pauses USING btree (queue_name);


--
-- Name: index_solid_queue_poll_all; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_solid_queue_poll_all ON public.solid_queue_ready_executions USING btree (priority, job_id);


--
-- Name: index_solid_queue_poll_by_queue; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_solid_queue_poll_by_queue ON public.solid_queue_ready_executions USING btree (queue_name, priority, job_id);


--
-- Name: index_solid_queue_processes_on_last_heartbeat_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_solid_queue_processes_on_last_heartbeat_at ON public.solid_queue_processes USING btree (last_heartbeat_at);


--
-- Name: index_solid_queue_processes_on_name_and_supervisor_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_solid_queue_processes_on_name_and_supervisor_id ON public.solid_queue_processes USING btree (name, supervisor_id);


--
-- Name: index_solid_queue_processes_on_supervisor_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_solid_queue_processes_on_supervisor_id ON public.solid_queue_processes USING btree (supervisor_id);


--
-- Name: index_solid_queue_ready_executions_on_job_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_solid_queue_ready_executions_on_job_id ON public.solid_queue_ready_executions USING btree (job_id);


--
-- Name: index_solid_queue_recurring_executions_on_job_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_solid_queue_recurring_executions_on_job_id ON public.solid_queue_recurring_executions USING btree (job_id);


--
-- Name: index_solid_queue_recurring_executions_on_task_key_and_run_at; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_solid_queue_recurring_executions_on_task_key_and_run_at ON public.solid_queue_recurring_executions USING btree (task_key, run_at);


--
-- Name: index_solid_queue_recurring_tasks_on_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_solid_queue_recurring_tasks_on_key ON public.solid_queue_recurring_tasks USING btree (key);


--
-- Name: index_solid_queue_recurring_tasks_on_static; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_solid_queue_recurring_tasks_on_static ON public.solid_queue_recurring_tasks USING btree (static);


--
-- Name: index_solid_queue_scheduled_executions_on_job_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_solid_queue_scheduled_executions_on_job_id ON public.solid_queue_scheduled_executions USING btree (job_id);


--
-- Name: index_solid_queue_semaphores_on_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_solid_queue_semaphores_on_expires_at ON public.solid_queue_semaphores USING btree (expires_at);


--
-- Name: index_solid_queue_semaphores_on_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_solid_queue_semaphores_on_key ON public.solid_queue_semaphores USING btree (key);


--
-- Name: index_solid_queue_semaphores_on_key_and_value; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_solid_queue_semaphores_on_key_and_value ON public.solid_queue_semaphores USING btree (key, value);


--
-- Name: index_subscription_adjustments_on_invoice_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_subscription_adjustments_on_invoice_id ON public.subscription_adjustments USING btree (invoice_id);


--
-- Name: index_subscription_adjustments_on_invoice_item_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_subscription_adjustments_on_invoice_item_id ON public.subscription_adjustments USING btree (invoice_item_id);


--
-- Name: index_subscription_adjustments_on_subscription_change_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_subscription_adjustments_on_subscription_change_id ON public.subscription_adjustments USING btree (subscription_change_id);


--
-- Name: index_subscription_adjustments_on_subscription_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_subscription_adjustments_on_subscription_id ON public.subscription_adjustments USING btree (subscription_id);


--
-- Name: index_subscription_adjustments_unbilled; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_subscription_adjustments_unbilled ON public.subscription_adjustments USING btree (subscription_id) WHERE (invoice_id IS NULL);


--
-- Name: index_subscription_changes_due; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_subscription_changes_due ON public.subscription_changes USING btree (effective_on) WHERE ((status)::text = 'scheduled'::text);


--
-- Name: index_subscription_changes_on_actor_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_subscription_changes_on_actor_id ON public.subscription_changes USING btree (actor_id);


--
-- Name: index_subscription_changes_on_subscription_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_subscription_changes_on_subscription_id ON public.subscription_changes USING btree (subscription_id);


--
-- Name: index_subscription_changes_one_scheduled; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_subscription_changes_one_scheduled ON public.subscription_changes USING btree (subscription_id) WHERE ((status)::text = 'scheduled'::text);


--
-- Name: index_subscription_items_on_additional_service_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_subscription_items_on_additional_service_id ON public.subscription_items USING btree (additional_service_id);


--
-- Name: index_subscription_items_on_pack_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_subscription_items_on_pack_id ON public.subscription_items USING btree (pack_id);


--
-- Name: index_subscription_items_on_pack_version_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_subscription_items_on_pack_version_id ON public.subscription_items USING btree (pack_version_id);


--
-- Name: index_subscription_items_on_price_version_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_subscription_items_on_price_version_id ON public.subscription_items USING btree (price_version_id);


--
-- Name: index_subscription_items_on_subscription_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_subscription_items_on_subscription_id ON public.subscription_items USING btree (subscription_id);


--
-- Name: index_subscription_items_on_subscription_plan_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_subscription_items_on_subscription_plan_id ON public.subscription_items USING btree (subscription_plan_id);


--
-- Name: index_subscription_items_one_open_base; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_subscription_items_one_open_base ON public.subscription_items USING btree (subscription_id) WHERE ((ends_on IS NULL) AND ((kind)::text = ANY ((ARRAY['plan'::character varying, 'pack'::character varying])::text[])));


--
-- Name: index_subscription_items_unique_open_extra; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_subscription_items_unique_open_extra ON public.subscription_items USING btree (subscription_id, additional_service_id) WHERE ((ends_on IS NULL) AND ((kind)::text = 'extra'::text));


--
-- Name: index_subscription_plans_on_lower_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_subscription_plans_on_lower_name ON public.subscription_plans USING btree (lower((name)::text));


--
-- Name: index_subscriptions_billing_due; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_subscriptions_billing_due ON public.subscriptions USING btree (current_period_end) WHERE ((status)::text = 'active'::text);


--
-- Name: index_subscriptions_on_created_by_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_subscriptions_on_created_by_id ON public.subscriptions USING btree (created_by_id);


--
-- Name: index_subscriptions_on_customer_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_subscriptions_on_customer_id ON public.subscriptions USING btree (customer_id);


--
-- Name: index_subscriptions_on_discount_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_subscriptions_on_discount_id ON public.subscriptions USING btree (discount_id);


--
-- Name: index_subscriptions_on_pack_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_subscriptions_on_pack_id ON public.subscriptions USING btree (pack_id);


--
-- Name: index_subscriptions_on_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_subscriptions_on_status ON public.subscriptions USING btree (status);


--
-- Name: index_subscriptions_on_subscription_plan_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_subscriptions_on_subscription_plan_id ON public.subscriptions USING btree (subscription_plan_id);


--
-- Name: index_users_on_customer_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_users_on_customer_id ON public.users USING btree (customer_id);


--
-- Name: index_users_on_lower_email; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_users_on_lower_email ON public.users USING btree (lower((email)::text));


--
-- Name: audit_events audit_events_append_only; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER audit_events_append_only BEFORE DELETE OR UPDATE ON public.audit_events FOR EACH ROW EXECUTE FUNCTION public.telesub_audit_events_append_only();


--
-- Name: invoice_items invoice_items_guard; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER invoice_items_guard BEFORE INSERT OR DELETE OR UPDATE ON public.invoice_items FOR EACH ROW EXECUTE FUNCTION public.telesub_invoice_items_guard();


--
-- Name: invoices invoices_guard; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER invoices_guard BEFORE DELETE OR UPDATE ON public.invoices FOR EACH ROW EXECUTE FUNCTION public.telesub_invoices_guard();


--
-- Name: price_versions price_versions_immutable; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER price_versions_immutable BEFORE DELETE OR UPDATE ON public.price_versions FOR EACH ROW EXECUTE FUNCTION public.telesub_price_versions_immutable();


--
-- Name: invoices fk_rails_0d349e632f; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invoices
    ADD CONSTRAINT fk_rails_0d349e632f FOREIGN KEY (customer_id) REFERENCES public.customers(id);


--
-- Name: invoice_items fk_rails_25bf3d2c5e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invoice_items
    ADD CONSTRAINT fk_rails_25bf3d2c5e FOREIGN KEY (invoice_id) REFERENCES public.invoices(id);


--
-- Name: subscription_items fk_rails_26148fad92; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscription_items
    ADD CONSTRAINT fk_rails_26148fad92 FOREIGN KEY (price_version_id) REFERENCES public.price_versions(id);


--
-- Name: subscriptions fk_rails_285f153dc3; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscriptions
    ADD CONSTRAINT fk_rails_285f153dc3 FOREIGN KEY (created_by_id) REFERENCES public.users(id);


--
-- Name: solid_queue_recurring_executions fk_rails_318a5533ed; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_recurring_executions
    ADD CONSTRAINT fk_rails_318a5533ed FOREIGN KEY (job_id) REFERENCES public.solid_queue_jobs(id) ON DELETE CASCADE;


--
-- Name: pack_version_services fk_rails_3209da2d88; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pack_version_services
    ADD CONSTRAINT fk_rails_3209da2d88 FOREIGN KEY (additional_service_id) REFERENCES public.additional_services(id);


--
-- Name: subscription_items fk_rails_32720efc5b; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscription_items
    ADD CONSTRAINT fk_rails_32720efc5b FOREIGN KEY (subscription_id) REFERENCES public.subscriptions(id);


--
-- Name: solid_queue_failed_executions fk_rails_39bbc7a631; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_failed_executions
    ADD CONSTRAINT fk_rails_39bbc7a631 FOREIGN KEY (job_id) REFERENCES public.solid_queue_jobs(id) ON DELETE CASCADE;


--
-- Name: subscriptions fk_rails_3ad00fda97; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscriptions
    ADD CONSTRAINT fk_rails_3ad00fda97 FOREIGN KEY (pack_id) REFERENCES public.packs(id);


--
-- Name: pack_versions fk_rails_422c034873; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pack_versions
    ADD CONSTRAINT fk_rails_422c034873 FOREIGN KEY (created_by_id) REFERENCES public.users(id);


--
-- Name: invoices fk_rails_457c900f6e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invoices
    ADD CONSTRAINT fk_rails_457c900f6e FOREIGN KEY (subscription_id) REFERENCES public.subscriptions(id);


--
-- Name: invoice_items fk_rails_4a6a264371; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invoice_items
    ADD CONSTRAINT fk_rails_4a6a264371 FOREIGN KEY (discount_id) REFERENCES public.discounts(id);


--
-- Name: pack_versions fk_rails_4b60abd5ba; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pack_versions
    ADD CONSTRAINT fk_rails_4b60abd5ba FOREIGN KEY (pack_id) REFERENCES public.packs(id);


--
-- Name: solid_queue_blocked_executions fk_rails_4cd34e2228; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_blocked_executions
    ADD CONSTRAINT fk_rails_4cd34e2228 FOREIGN KEY (job_id) REFERENCES public.solid_queue_jobs(id) ON DELETE CASCADE;


--
-- Name: subscription_items fk_rails_50bbc0b09a; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscription_items
    ADD CONSTRAINT fk_rails_50bbc0b09a FOREIGN KEY (pack_id) REFERENCES public.packs(id);


--
-- Name: payments fk_rails_62d18ea517; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT fk_rails_62d18ea517 FOREIGN KEY (invoice_id) REFERENCES public.invoices(id);


--
-- Name: subscription_adjustments fk_rails_64a9a540fa; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscription_adjustments
    ADD CONSTRAINT fk_rails_64a9a540fa FOREIGN KEY (invoice_id) REFERENCES public.invoices(id);


--
-- Name: idempotency_records fk_rails_6602c1e61f; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.idempotency_records
    ADD CONSTRAINT fk_rails_6602c1e61f FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: subscriptions fk_rails_66eb6b32c1; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscriptions
    ADD CONSTRAINT fk_rails_66eb6b32c1 FOREIGN KEY (customer_id) REFERENCES public.customers(id);


--
-- Name: invoice_items fk_rails_685768e9ee; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invoice_items
    ADD CONSTRAINT fk_rails_685768e9ee FOREIGN KEY (subscription_item_id) REFERENCES public.subscription_items(id);


--
-- Name: subscription_items fk_rails_6bf4dafc8f; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscription_items
    ADD CONSTRAINT fk_rails_6bf4dafc8f FOREIGN KEY (pack_version_id) REFERENCES public.pack_versions(id);


--
-- Name: subscription_items fk_rails_752bfd0a89; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscription_items
    ADD CONSTRAINT fk_rails_752bfd0a89 FOREIGN KEY (subscription_plan_id) REFERENCES public.subscription_plans(id);


--
-- Name: sessions fk_rails_758836b4f0; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sessions
    ADD CONSTRAINT fk_rails_758836b4f0 FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: solid_queue_ready_executions fk_rails_81fcbd66af; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_ready_executions
    ADD CONSTRAINT fk_rails_81fcbd66af FOREIGN KEY (job_id) REFERENCES public.solid_queue_jobs(id) ON DELETE CASCADE;


--
-- Name: subscriptions fk_rails_8790191364; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscriptions
    ADD CONSTRAINT fk_rails_8790191364 FOREIGN KEY (subscription_plan_id) REFERENCES public.subscription_plans(id);


--
-- Name: users fk_rails_880e646010; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT fk_rails_880e646010 FOREIGN KEY (customer_id) REFERENCES public.customers(id);


--
-- Name: invoices fk_rails_91bf194556; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invoices
    ADD CONSTRAINT fk_rails_91bf194556 FOREIGN KEY (voided_by_id) REFERENCES public.users(id);


--
-- Name: solid_queue_claimed_executions fk_rails_9cfe4d4944; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_claimed_executions
    ADD CONSTRAINT fk_rails_9cfe4d4944 FOREIGN KEY (job_id) REFERENCES public.solid_queue_jobs(id) ON DELETE CASCADE;


--
-- Name: payments fk_rails_a81a84f0a4; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT fk_rails_a81a84f0a4 FOREIGN KEY (actor_id) REFERENCES public.users(id);


--
-- Name: discounts fk_rails_ac5b431054; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.discounts
    ADD CONSTRAINT fk_rails_ac5b431054 FOREIGN KEY (created_by_id) REFERENCES public.users(id);


--
-- Name: pack_version_services fk_rails_b80b6a9e38; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pack_version_services
    ADD CONSTRAINT fk_rails_b80b6a9e38 FOREIGN KEY (pack_version_id) REFERENCES public.pack_versions(id) ON DELETE CASCADE;


--
-- Name: subscription_adjustments fk_rails_c051e505e6; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscription_adjustments
    ADD CONSTRAINT fk_rails_c051e505e6 FOREIGN KEY (invoice_item_id) REFERENCES public.invoice_items(id);


--
-- Name: solid_queue_scheduled_executions fk_rails_c4316f352d; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.solid_queue_scheduled_executions
    ADD CONSTRAINT fk_rails_c4316f352d FOREIGN KEY (job_id) REFERENCES public.solid_queue_jobs(id) ON DELETE CASCADE;


--
-- Name: subscription_changes fk_rails_c48763eab3; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscription_changes
    ADD CONSTRAINT fk_rails_c48763eab3 FOREIGN KEY (subscription_id) REFERENCES public.subscriptions(id);


--
-- Name: subscription_adjustments fk_rails_c53bae4134; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscription_adjustments
    ADD CONSTRAINT fk_rails_c53bae4134 FOREIGN KEY (subscription_id) REFERENCES public.subscriptions(id);


--
-- Name: subscriptions fk_rails_c7bba2837d; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscriptions
    ADD CONSTRAINT fk_rails_c7bba2837d FOREIGN KEY (discount_id) REFERENCES public.discounts(id);


--
-- Name: subscription_adjustments fk_rails_d57e3f87d4; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscription_adjustments
    ADD CONSTRAINT fk_rails_d57e3f87d4 FOREIGN KEY (subscription_change_id) REFERENCES public.subscription_changes(id);


--
-- Name: audit_events fk_rails_dd1f3a471a; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.audit_events
    ADD CONSTRAINT fk_rails_dd1f3a471a FOREIGN KEY (actor_id) REFERENCES public.users(id);


--
-- Name: notifications fk_rails_e82fd73b00; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notifications
    ADD CONSTRAINT fk_rails_e82fd73b00 FOREIGN KEY (customer_id) REFERENCES public.customers(id);


--
-- Name: subscription_changes fk_rails_e8a9c2c1c9; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscription_changes
    ADD CONSTRAINT fk_rails_e8a9c2c1c9 FOREIGN KEY (actor_id) REFERENCES public.users(id);


--
-- Name: subscription_items fk_rails_ec6539c7c7; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscription_items
    ADD CONSTRAINT fk_rails_ec6539c7c7 FOREIGN KEY (additional_service_id) REFERENCES public.additional_services(id);


--
-- Name: app_settings fk_rails_f31be33b10; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.app_settings
    ADD CONSTRAINT fk_rails_f31be33b10 FOREIGN KEY (updated_by_id) REFERENCES public.users(id);


--
-- Name: price_versions fk_rails_f71470bada; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.price_versions
    ADD CONSTRAINT fk_rails_f71470bada FOREIGN KEY (created_by_id) REFERENCES public.users(id);


--
-- PostgreSQL database dump complete
--

SET search_path TO "$user", public;

INSERT INTO "schema_migrations" (version) VALUES
('20261215000009'),
('20261215000008'),
('20261215000007'),
('20261215000006'),
('20261215000005'),
('20261215000004'),
('20261215000003'),
('20261215000002'),
('20261215000001'),
('20250320000717'),
('20250311202656'),
('20250311202154'),
('20250311151911'),
('20250310212358'),
('20250310002604'),
('20250309225640'),
('20250309055049'),
('20250309054644');

