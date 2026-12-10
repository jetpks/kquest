--
-- PostgreSQL database dump
--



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
-- Name: vector; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS vector WITH SCHEMA public;


--
-- Name: EXTENSION vector; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON EXTENSION vector IS 'vector data type and ivfflat and hnsw access methods';


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: briefing_turns; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.briefing_turns (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    quest_id uuid NOT NULL,
    session_id uuid NOT NULL,
    seq integer NOT NULL,
    body text NOT NULL,
    state text DEFAULT 'enqueued'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    consumed_at timestamp with time zone,
    CONSTRAINT ck_briefing_turns_body_nonempty CHECK ((char_length(btrim(body)) > 0)),
    CONSTRAINT ck_briefing_turns_seq_positive CHECK ((seq >= 1)),
    CONSTRAINT ck_briefing_turns_state CHECK ((state = ANY (ARRAY['enqueued'::text, 'consumed'::text, 'skipped'::text])))
);


--
-- Name: cap_records; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.cap_records (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    quest_id uuid,
    surface text NOT NULL,
    requested integer NOT NULL,
    cap integer NOT NULL,
    existed integer NOT NULL,
    occurred_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_cap_records_cap_positive CHECK ((cap > 0)),
    CONSTRAINT ck_cap_records_existed_nonneg CHECK ((existed >= 0)),
    CONSTRAINT ck_cap_records_requested_nonneg CHECK ((requested >= 0)),
    CONSTRAINT ck_cap_records_surface_nonempty CHECK ((char_length(btrim(surface)) > 0))
);


--
-- Name: chapter_builds; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.chapter_builds (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    quest_id uuid NOT NULL,
    chapter_id uuid NOT NULL,
    phase_id uuid NOT NULL,
    note text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_chapter_builds_note CHECK ((char_length(btrim(note)) > 0))
);


--
-- Name: chapter_claims; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.chapter_claims (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    quest_id uuid NOT NULL,
    chapter_id uuid NOT NULL,
    claim_id uuid NOT NULL,
    role text DEFAULT 'supporting'::text NOT NULL,
    "position" integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    set_by text DEFAULT 'operator'::text NOT NULL,
    reason text,
    cosine real,
    CONSTRAINT ck_chapter_claims_cosine CHECK (((cosine IS NULL) OR ((cosine >= (0)::double precision) AND (cosine <= (2)::double precision)))),
    CONSTRAINT ck_chapter_claims_position CHECK (("position" >= 1)),
    CONSTRAINT ck_chapter_claims_role CHECK ((role = ANY (ARRAY['intended'::text, 'supporting'::text]))),
    CONSTRAINT ck_chapter_claims_set_by CHECK ((set_by = ANY (ARRAY['model'::text, 'operator'::text])))
);


--
-- Name: chapters; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.chapters (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    quest_id uuid NOT NULL,
    "position" integer NOT NULL,
    title text NOT NULL,
    intent text,
    state text DEFAULT 'active'::text NOT NULL,
    source text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    theta text,
    theta_set_by text,
    theta_reason text,
    expansion_kind text,
    expansion_set_by text,
    expansion_reason text,
    CONSTRAINT ck_chapters_expansion_kind CHECK (((expansion_kind IS NULL) OR (expansion_kind = ANY (ARRAY['aspect'::text, 'refinement'::text, 'rival'::text])))),
    CONSTRAINT ck_chapters_expansion_provenance CHECK ((((expansion_kind IS NULL) AND (expansion_set_by IS NULL) AND (expansion_reason IS NULL)) OR ((expansion_kind IS NOT NULL) AND (expansion_set_by IS NOT NULL) AND (expansion_reason IS NOT NULL) AND (expansion_reason ~ '\S'::text)))),
    CONSTRAINT ck_chapters_expansion_set_by CHECK (((expansion_set_by IS NULL) OR (expansion_set_by = ANY (ARRAY['model'::text, 'operator'::text])))),
    CONSTRAINT ck_chapters_position CHECK (("position" >= 1)),
    CONSTRAINT ck_chapters_state CHECK ((state = ANY (ARRAY['proposed'::text, 'active'::text, 'further_work'::text, 'retired'::text]))),
    CONSTRAINT ck_chapters_theta CHECK (((theta IS NULL) OR (theta = ANY (ARRAY['depth'::text, 'balanced'::text, 'breadth'::text])))),
    CONSTRAINT ck_chapters_theta_provenance CHECK ((((theta IS NULL) AND (theta_set_by IS NULL) AND (theta_reason IS NULL)) OR ((theta IS NOT NULL) AND (theta_set_by IS NOT NULL) AND (theta_reason IS NOT NULL) AND (theta_reason ~ '\S'::text)))),
    CONSTRAINT ck_chapters_theta_set_by CHECK (((theta_set_by IS NULL) OR (theta_set_by = ANY (ARRAY['model'::text, 'operator'::text])))),
    CONSTRAINT ck_chapters_title CHECK ((char_length(btrim(title)) > 0))
);


--
-- Name: chunk_strategies; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.chunk_strategies (
    id uuid DEFAULT uuidv7() NOT NULL,
    name text NOT NULL,
    version integer NOT NULL,
    target_bytes integer NOT NULL,
    overlap_bytes integer NOT NULL,
    paragraph_aligned boolean NOT NULL,
    notes text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_chunk_strategies_name CHECK ((name ~ '^[a-z0-9][a-z0-9-]*$'::text)),
    CONSTRAINT ck_chunk_strategies_overlap CHECK ((overlap_bytes >= 0)),
    CONSTRAINT ck_chunk_strategies_overlap_lt_target CHECK ((overlap_bytes < target_bytes)),
    CONSTRAINT ck_chunk_strategies_target CHECK ((target_bytes > 0)),
    CONSTRAINT ck_chunk_strategies_version CHECK ((version >= 1))
);


--
-- Name: chunks; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.chunks (
    id uuid DEFAULT uuidv7() NOT NULL,
    source_id uuid NOT NULL,
    user_id uuid NOT NULL,
    strategy_id uuid NOT NULL,
    ordinal integer NOT NULL,
    text text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    search_tsv tsvector GENERATED ALWAYS AS (to_tsvector('english'::regconfig, text)) STORED,
    byte_start integer NOT NULL,
    byte_end integer NOT NULL,
    snapshot_byte_count integer NOT NULL,
    CONSTRAINT ck_chunks_len_coherent CHECK ((octet_length(text) = (byte_end - byte_start))),
    CONSTRAINT ck_chunks_offsets CHECK ((byte_end > byte_start)),
    CONSTRAINT ck_chunks_ordinal CHECK ((ordinal >= 1)),
    CONSTRAINT ck_chunks_snapshot_bytes CHECK ((snapshot_byte_count > 0)),
    CONSTRAINT ck_chunks_span_bounded CHECK ((byte_end <= snapshot_byte_count)),
    CONSTRAINT ck_chunks_start CHECK ((byte_start >= 0)),
    CONSTRAINT ck_chunks_text_nonempty CHECK ((char_length(text) > 0))
);


--
-- Name: claim_derivations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.claim_derivations (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    quest_id uuid NOT NULL,
    claim_id uuid NOT NULL,
    parent_claim_id uuid NOT NULL,
    "position" integer NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    kind text DEFAULT 'restatement'::text NOT NULL,
    kind_set_by text DEFAULT 'unknown'::text NOT NULL,
    CONSTRAINT ck_claim_derivations_kind CHECK ((kind = ANY (ARRAY['restatement'::text, 'accumulation'::text, 'synthesis'::text]))),
    CONSTRAINT ck_claim_derivations_kind_set_by CHECK ((kind_set_by = ANY (ARRAY['unknown'::text, 'model'::text, 'operator'::text]))),
    CONSTRAINT ck_claim_derivations_no_self CHECK ((claim_id <> parent_claim_id)),
    CONSTRAINT ck_claim_derivations_position CHECK (("position" >= 1))
);


--
-- Name: claims; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.claims (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    quest_id uuid NOT NULL,
    quest_seq integer NOT NULL,
    text text NOT NULL,
    canonical_text text GENERATED ALWAYS AS (btrim(regexp_replace(NORMALIZE(text, NFC), '[ \t\n\r\f\v]+'::text, ' '::text, 'g'::text), (((((' '::text || chr(9)) || chr(10)) || chr(13)) || chr(11)) || chr(12)))) STORED,
    terminal_type text,
    terminal_basis text,
    urn text NOT NULL,
    origin_quest_id uuid,
    created_session_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    built_for_chapter_id uuid,
    CONSTRAINT ck_claims_seq CHECK ((quest_seq >= 1)),
    CONSTRAINT ck_claims_terminal_basis_nonempty CHECK (((terminal_basis IS NULL) OR (char_length(btrim(terminal_basis)) > 0))),
    CONSTRAINT ck_claims_terminal_pair CHECK (((terminal_type IS NULL) = (terminal_basis IS NULL))),
    CONSTRAINT ck_claims_terminal_type CHECK ((terminal_type = ANY (ARRAY['definitional-mathematical'::text, 'primary-empirical'::text, 'residual-uncertainty'::text]))),
    CONSTRAINT ck_claims_text_nonempty CHECK ((char_length(btrim(text, (((((' '::text || chr(9)) || chr(10)) || chr(13)) || chr(11)) || chr(12)))) > 0)),
    CONSTRAINT ck_claims_urn_format CHECK ((urn ~ '^kb:claim:[1-9A-HJ-NP-Za-km-z]{10}$'::text))
);


--
-- Name: conflict_sources; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.conflict_sources (
    conflict_id uuid NOT NULL,
    source_id uuid NOT NULL,
    user_id uuid NOT NULL
);


--
-- Name: conflicts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.conflicts (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    quest_id uuid NOT NULL,
    claim_id uuid NOT NULL,
    divergence text NOT NULL,
    resolution_hypothesis text,
    created_session_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_conflicts_divergence_nonempty CHECK ((char_length(btrim(divergence)) > 0)),
    CONSTRAINT ck_conflicts_hypothesis_nonempty CHECK (((resolution_hypothesis IS NULL) OR (char_length(btrim(resolution_hypothesis)) > 0)))
);


--
-- Name: documents; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.documents (
    id bigint NOT NULL,
    attachment_data text,
    byte_count bigint,
    created_at timestamp with time zone NOT NULL,
    processed_at timestamp with time zone,
    updated_at timestamp with time zone NOT NULL
);


--
-- Name: documents_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.documents ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.documents_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: emb_bge_m3_1024; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.emb_bge_m3_1024 (
    id uuid DEFAULT uuidv7() NOT NULL,
    model_id uuid NOT NULL,
    model_status text NOT NULL,
    user_id uuid NOT NULL,
    target_kind text NOT NULL,
    chunk_id uuid,
    claim_id uuid,
    need_id uuid,
    embedding public.vector(1024) NOT NULL,
    embedded_text text NOT NULL,
    job_id uuid NOT NULL,
    embedded_at timestamp with time zone DEFAULT now() NOT NULL,
    chapter_id uuid,
    CONSTRAINT ck_emb_bge_m3_1024_kind CHECK ((target_kind = ANY (ARRAY['chunk'::text, 'claim'::text, 'frontier_need'::text, 'chapter'::text]))),
    CONSTRAINT ck_emb_bge_m3_1024_model CHECK ((model_id = '92000000-0000-4000-8000-000000000001'::uuid)),
    CONSTRAINT ck_emb_bge_m3_1024_status CHECK ((model_status = 'active'::text)),
    CONSTRAINT ck_emb_bge_m3_1024_target_exactly_one CHECK (((((((chunk_id IS NOT NULL))::integer + ((claim_id IS NOT NULL))::integer) + ((need_id IS NOT NULL))::integer) + ((chapter_id IS NOT NULL))::integer) = 1)),
    CONSTRAINT ck_emb_bge_m3_1024_target_matches_kind CHECK ((target_kind =
CASE
    WHEN (chunk_id IS NOT NULL) THEN 'chunk'::text
    WHEN (claim_id IS NOT NULL) THEN 'claim'::text
    WHEN (need_id IS NOT NULL) THEN 'frontier_need'::text
    ELSE 'chapter'::text
END)),
    CONSTRAINT ck_emb_bge_m3_1024_text_nonempty CHECK ((char_length(embedded_text) > 0))
);


--
-- Name: emb_minilm_ab_384; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.emb_minilm_ab_384 (
    id uuid DEFAULT uuidv7() NOT NULL,
    model_id uuid NOT NULL,
    model_status text NOT NULL,
    user_id uuid NOT NULL,
    target_kind text NOT NULL,
    chunk_id uuid,
    claim_id uuid,
    need_id uuid,
    embedding public.vector(384) NOT NULL,
    embedded_text text NOT NULL,
    job_id uuid NOT NULL,
    embedded_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_emb_minilm_ab_384_kind CHECK ((target_kind = ANY (ARRAY['chunk'::text, 'claim'::text, 'frontier_need'::text]))),
    CONSTRAINT ck_emb_minilm_ab_384_model CHECK ((model_id = '92000000-0000-4000-8000-000000000002'::uuid)),
    CONSTRAINT ck_emb_minilm_ab_384_status CHECK ((model_status = 'active'::text)),
    CONSTRAINT ck_emb_minilm_ab_384_target_exactly_one CHECK ((((((chunk_id IS NOT NULL))::integer + ((claim_id IS NOT NULL))::integer) + ((need_id IS NOT NULL))::integer) = 1)),
    CONSTRAINT ck_emb_minilm_ab_384_target_matches_kind CHECK ((target_kind =
CASE
    WHEN (chunk_id IS NOT NULL) THEN 'chunk'::text
    WHEN (claim_id IS NOT NULL) THEN 'claim'::text
    ELSE 'frontier_need'::text
END)),
    CONSTRAINT ck_emb_minilm_ab_384_text_nonempty CHECK ((char_length(embedded_text) > 0))
);


--
-- Name: embed_jobs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.embed_jobs (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    quest_id uuid,
    phase_id uuid,
    kind text NOT NULL,
    model_id uuid,
    target_kind text,
    strategy_id uuid,
    source_id uuid,
    state text DEFAULT 'pending'::text NOT NULL,
    idem_key text NOT NULL,
    total_items integer DEFAULT 0 NOT NULL,
    done_items integer DEFAULT 0 NOT NULL,
    started_at timestamp with time zone,
    ended_at timestamp with time zone,
    error_note text,
    usage_event_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_embed_jobs_complete_spend CHECK (((kind <> 'embed'::text) OR (state <> 'complete'::text) OR (usage_event_id IS NOT NULL))),
    CONSTRAINT ck_embed_jobs_complete_terminal CHECK (((state <> 'complete'::text) OR ((done_items = total_items) AND (error_note IS NULL)))),
    CONSTRAINT ck_embed_jobs_done CHECK ((done_items >= 0)),
    CONSTRAINT ck_embed_jobs_end_pair CHECK (((state = ANY (ARRAY['complete'::text, 'failed'::text])) = (ended_at IS NOT NULL))),
    CONSTRAINT ck_embed_jobs_error_note CHECK (((error_note IS NULL) OR (char_length(btrim(error_note)) > 0))),
    CONSTRAINT ck_embed_jobs_error_pair CHECK (((state = 'failed'::text) = (error_note IS NOT NULL))),
    CONSTRAINT ck_embed_jobs_idem_key CHECK ((char_length(btrim(idem_key)) > 0)),
    CONSTRAINT ck_embed_jobs_kind CHECK ((kind = ANY (ARRAY['fetch'::text, 'chunk'::text, 'embed'::text]))),
    CONSTRAINT ck_embed_jobs_model_pair CHECK (((model_id IS NOT NULL) = (kind = 'embed'::text))),
    CONSTRAINT ck_embed_jobs_progress CHECK ((done_items <= total_items)),
    CONSTRAINT ck_embed_jobs_run_pair CHECK (((state = ANY (ARRAY['running'::text, 'complete'::text, 'failed'::text])) = (started_at IS NOT NULL))),
    CONSTRAINT ck_embed_jobs_scope CHECK (((kind <> 'embed'::text) OR (quest_id IS NOT NULL))),
    CONSTRAINT ck_embed_jobs_state CHECK ((state = ANY (ARRAY['pending'::text, 'running'::text, 'complete'::text, 'failed'::text]))),
    CONSTRAINT ck_embed_jobs_strategy_required CHECK (((kind <> 'chunk'::text) OR (strategy_id IS NOT NULL))),
    CONSTRAINT ck_embed_jobs_strategy_scope CHECK (((strategy_id IS NULL) OR (kind = 'chunk'::text) OR ((kind = 'embed'::text) AND (target_kind = 'chunk'::text)))),
    CONSTRAINT ck_embed_jobs_target_kind CHECK (((target_kind IS NULL) OR (target_kind = ANY (ARRAY['chunk'::text, 'claim'::text, 'frontier_need'::text, 'chapter'::text])))),
    CONSTRAINT ck_embed_jobs_target_pair CHECK (((target_kind IS NOT NULL) = (kind = 'embed'::text))),
    CONSTRAINT ck_embed_jobs_times CHECK (((ended_at IS NULL) OR ((started_at IS NOT NULL) AND (ended_at >= started_at)))),
    CONSTRAINT ck_embed_jobs_total CHECK ((total_items >= 0)),
    CONSTRAINT ck_embed_jobs_usage_kind CHECK (((usage_event_id IS NULL) OR ((kind = 'embed'::text) AND (state = 'complete'::text))))
);


--
-- Name: embedding_models; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.embedding_models (
    id uuid DEFAULT uuidv7() NOT NULL,
    slug text NOT NULL,
    wire_name text NOT NULL,
    provider text NOT NULL,
    endpoint text NOT NULL,
    api_key_ref text,
    dimensions integer NOT NULL,
    metric text DEFAULT 'cosine'::text NOT NULL,
    batch_max_texts integer DEFAULT 64 NOT NULL,
    input_max_chars integer DEFAULT 8192 NOT NULL,
    status text DEFAULT 'active'::text NOT NULL,
    retired_at timestamp with time zone,
    table_name text NOT NULL,
    registered_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_embedding_models_batch CHECK ((batch_max_texts > 0)),
    CONSTRAINT ck_embedding_models_dims CHECK (((dimensions >= 1) AND (dimensions <= 2000))),
    CONSTRAINT ck_embedding_models_endpoint CHECK ((endpoint ~ '^https?://'::text)),
    CONSTRAINT ck_embedding_models_input_chars CHECK ((input_max_chars > 0)),
    CONSTRAINT ck_embedding_models_metric CHECK ((metric = ANY (ARRAY['cosine'::text, 'ip'::text, 'l2'::text]))),
    CONSTRAINT ck_embedding_models_provider CHECK ((char_length(btrim(provider)) > 0)),
    CONSTRAINT ck_embedding_models_retire_pair CHECK (((status = 'retired'::text) = (retired_at IS NOT NULL))),
    CONSTRAINT ck_embedding_models_slug CHECK ((slug ~ '^[a-z0-9][a-z0-9-]*$'::text)),
    CONSTRAINT ck_embedding_models_slug_table CHECK ((table_name = ('emb_'::text || replace(slug, '-'::text, '_'::text)))),
    CONSTRAINT ck_embedding_models_status CHECK ((status = ANY (ARRAY['active'::text, 'retired'::text]))),
    CONSTRAINT ck_embedding_models_table_name CHECK ((table_name ~ '^emb_[a-z0-9_]+$'::text)),
    CONSTRAINT ck_embedding_models_wire_name CHECK ((char_length(btrim(wire_name)) > 0))
);


--
-- Name: engine_config; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.engine_config (
    key text NOT NULL,
    value numeric NOT NULL,
    mode text DEFAULT 'advisory'::text NOT NULL,
    provenance text NOT NULL,
    CONSTRAINT ck_engine_config_mode CHECK ((mode = ANY (ARRAY['advisory'::text, 'hard'::text]))),
    CONSTRAINT ck_engine_config_value CHECK ((value >= (0)::numeric))
);


--
-- Name: evidence; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.evidence (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    quest_id uuid NOT NULL,
    source_id uuid NOT NULL,
    reading text NOT NULL,
    created_session_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    byte_start integer NOT NULL,
    byte_end integer NOT NULL,
    snapshot_byte_count integer NOT NULL,
    CONSTRAINT ck_evidence_range_bounded CHECK ((byte_end <= snapshot_byte_count)),
    CONSTRAINT ck_evidence_range_order CHECK ((byte_end > byte_start)),
    CONSTRAINT ck_evidence_range_start CHECK ((byte_start >= 0)),
    CONSTRAINT ck_evidence_reading_nonempty CHECK ((char_length(btrim(reading)) > 0)),
    CONSTRAINT ck_evidence_snapshot_bytes CHECK ((snapshot_byte_count > 0))
);


--
-- Name: evidence_edges; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.evidence_edges (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    quest_id uuid NOT NULL,
    evidence_id uuid NOT NULL,
    relation text NOT NULL,
    claim_id uuid NOT NULL,
    "position" integer NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_evidence_edges_position CHECK (("position" >= 1)),
    CONSTRAINT ck_evidence_edges_relation CHECK ((relation = ANY (ARRAY['supports'::text, 'contradicts'::text, 'undercuts'::text, 'explains-away'::text])))
);


--
-- Name: frontier_entries; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.frontier_entries (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    quest_id uuid NOT NULL,
    claim_id uuid,
    need text NOT NULL,
    uncertainty integer NOT NULL,
    relevance integer NOT NULL,
    state text DEFAULT 'open'::text NOT NULL,
    spawned_by_phase_id uuid NOT NULL,
    closed_at timestamp with time zone,
    closure_type text,
    opened_at timestamp with time zone DEFAULT now() NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    chapter_id uuid,
    chapter_set_by text,
    chapter_reason text,
    closure_note text,
    parent_id uuid,
    expansion_kind text,
    expansion_set_by text,
    expansion_reason text,
    CONSTRAINT ck_frontier_closure_note CHECK ((((closure_type IS NULL) AND ((closure_note IS NULL) OR (NOT (closure_note ~ '\S'::text)))) OR (COALESCE((closure_type = ANY (ARRAY['fetch'::text, 'internal'::text, 'refusal'::text])), false) AND ((closure_note IS NULL) OR (closure_note ~ '\S'::text))) OR (COALESCE((closure_type = ANY (ARRAY['undetermined'::text, 'not-checkable'::text])), false) AND ((closure_note IS NOT NULL) AND (closure_note ~ '\S'::text))))),
    CONSTRAINT ck_frontier_closure_pair CHECK ((((state = 'proposed'::text) AND (closed_at IS NULL) AND (closure_type IS NULL)) OR ((state = 'open'::text) AND (closed_at IS NULL) AND (closure_type IS NULL)) OR ((state = 'closed'::text) AND (closed_at IS NOT NULL) AND (closure_type IS NOT NULL)))),
    CONSTRAINT ck_frontier_closure_type CHECK ((closure_type = ANY (ARRAY['fetch'::text, 'internal'::text, 'refusal'::text, 'undetermined'::text, 'not-checkable'::text]))),
    CONSTRAINT ck_frontier_entries_chapter_provenance CHECK ((((chapter_id IS NULL) AND (chapter_set_by IS NULL)) OR ((chapter_id IS NOT NULL) AND (chapter_set_by IS NOT NULL)))),
    CONSTRAINT ck_frontier_entries_chapter_set_by CHECK (((chapter_set_by IS NULL) OR (chapter_set_by = ANY (ARRAY['model'::text, 'operator'::text])))),
    CONSTRAINT ck_frontier_expansion_kind CHECK (((expansion_kind IS NULL) OR (expansion_kind = ANY (ARRAY['aspect'::text, 'refinement'::text, 'rival'::text])))),
    CONSTRAINT ck_frontier_expansion_provenance CHECK ((((parent_id IS NULL) AND (expansion_kind IS NULL) AND (expansion_set_by IS NULL) AND (expansion_reason IS NULL)) OR ((parent_id IS NULL) AND (chapter_id IS NOT NULL) AND (expansion_kind IS NOT NULL) AND (expansion_set_by IS NOT NULL) AND (expansion_reason IS NOT NULL) AND (expansion_reason ~ '\S'::text)) OR ((parent_id IS NOT NULL) AND (expansion_kind IS NOT NULL) AND (expansion_set_by IS NOT NULL) AND (expansion_reason IS NOT NULL) AND (expansion_reason ~ '\S'::text)))),
    CONSTRAINT ck_frontier_expansion_set_by CHECK (((expansion_set_by IS NULL) OR (expansion_set_by = ANY (ARRAY['model'::text, 'operator'::text])))),
    CONSTRAINT ck_frontier_need_nonempty CHECK ((char_length(btrim(need)) > 0)),
    CONSTRAINT ck_frontier_parent_exclusive CHECK (((parent_id IS NULL) OR (chapter_id IS NULL))),
    CONSTRAINT ck_frontier_parent_not_self CHECK (((parent_id IS NULL) OR (parent_id <> id))),
    CONSTRAINT ck_frontier_relevance CHECK (((relevance >= 1) AND (relevance <= 5))),
    CONSTRAINT ck_frontier_state CHECK ((state = ANY (ARRAY['proposed'::text, 'open'::text, 'closed'::text]))),
    CONSTRAINT ck_frontier_uncertainty CHECK (((uncertainty >= 1) AND (uncertainty <= 5)))
);


--
-- Name: ladder_passes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ladder_passes (
    id uuid NOT NULL,
    model text NOT NULL,
    rung text NOT NULL,
    serving_stack text NOT NULL,
    passed_at timestamp with time zone NOT NULL,
    evidence_ref text NOT NULL,
    passed_by text NOT NULL,
    CONSTRAINT ladder_passes_rung_check CHECK ((rung = ANY (ARRAY['probe'::text, 'smoke'::text, 'partial'::text, 'full'::text])))
);


--
-- Name: llm_providers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.llm_providers (
    id uuid DEFAULT uuidv7() NOT NULL,
    name text NOT NULL,
    base_url text NOT NULL,
    api_key_ref text,
    dialect text,
    model_id text NOT NULL,
    context_window integer NOT NULL,
    max_tokens integer,
    reasoning boolean NOT NULL,
    thinking_level_map jsonb,
    timeout_s integer,
    ttfb_timeout_s integer,
    inactivity_timeout_s integer,
    max_retries integer,
    cache_wall_tokens integer,
    cost_per_mtok_in numeric(12,6),
    cost_per_mtok_out numeric(12,6),
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    tokenizer_encoding text DEFAULT 'qwen38'::text NOT NULL,
    CONSTRAINT ck_llm_providers_api_key_ref CHECK (((api_key_ref IS NULL) OR (api_key_ref ~ '^env:[A-Za-z_][A-Za-z0-9_]*$'::text))),
    CONSTRAINT ck_llm_providers_base_url_nonempty CHECK ((char_length(btrim(base_url)) > 0)),
    CONSTRAINT ck_llm_providers_ceilings_positive CHECK (((cache_wall_tokens IS NULL) OR (cache_wall_tokens > 0))),
    CONSTRAINT ck_llm_providers_context_window CHECK ((context_window > 0)),
    CONSTRAINT ck_llm_providers_costs_nonneg CHECK ((((cost_per_mtok_in IS NULL) OR (cost_per_mtok_in >= (0)::numeric)) AND ((cost_per_mtok_out IS NULL) OR (cost_per_mtok_out >= (0)::numeric)))),
    CONSTRAINT ck_llm_providers_model_id_nonempty CHECK ((char_length(btrim(model_id)) > 0)),
    CONSTRAINT ck_llm_providers_name_nonempty CHECK ((char_length(btrim(name)) > 0)),
    CONSTRAINT ck_llm_providers_retries_nonneg CHECK (((max_retries IS NULL) OR (max_retries >= 0))),
    CONSTRAINT ck_llm_providers_timeouts_positive CHECK ((((timeout_s IS NULL) OR (timeout_s > 0)) AND ((ttfb_timeout_s IS NULL) OR (ttfb_timeout_s > 0)) AND ((inactivity_timeout_s IS NULL) OR (inactivity_timeout_s > 0))))
);


--
-- Name: phase_transitions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.phase_transitions (
    id uuid DEFAULT uuidv7() NOT NULL,
    ordinal integer NOT NULL,
    from_phase text NOT NULL,
    event text NOT NULL,
    guard text NOT NULL,
    to_phase text NOT NULL,
    phase_kind_exit text NOT NULL,
    evidence text NOT NULL,
    CONSTRAINT ck_phase_transitions_event CHECK ((event = ANY (ARRAY['phase_complete'::text, 'graph_invalid'::text, 'transcript_ceiling'::text, 'slow_stall_unattended'::text, 'retry_cap_exhausted'::text, 'budget_exhausted'::text, 'phase_cap'::text, 'verification_failed'::text]))),
    CONSTRAINT ck_phase_transitions_from_phase CHECK ((from_phase = ANY (ARRAY['briefing-init'::text, 'decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'any-phase'::text, 'any-work-phase'::text, 'any-finisher-phase'::text, 'descent-drain'::text, 'settle'::text, 'corroborate'::text, 'explore'::text, 'survey'::text, 'remediate'::text]))),
    CONSTRAINT ck_phase_transitions_guard_nonempty CHECK ((char_length(btrim(guard)) > 0)),
    CONSTRAINT ck_phase_transitions_ordinal CHECK ((ordinal >= 1)),
    CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK ((phase_kind_exit = ANY (ARRAY['autonomy-handoff'::text, 'counter-exit'::text, 'mass-floor-gate'::text, 'mass-decay-armed'::text, 'mass-decay-primary'::text, 'plateau-cut-backstop'::text, 'drained-exit'::text, 'descent-repeat'::text, 'citation-coverage-exit'::text, 'verification-terminal'::text, 'rework-pause'::text, 'route-to-synthesis'::text, 'pause-and-present'::text, 'stop-loud'::text, 'drain-entry'::text, 'drain-repeat'::text, 'settle-repeat'::text, 'queue-drained-exit'::text, 'corroborate-repeat'::text, 'explore-repeat'::text, 'survey-repeat'::text, 'budget-done'::text, 'graph-remediate'::text, 'remediated-return'::text, 'survey-build'::text, 'explore-build'::text, 'theta-band-handoff'::text, 'map-promote'::text, 'map-empty-exit'::text, 'staged-wait'::text, 'section-review-rearm'::text, 'section-escalate'::text, 'section-revise'::text, 'section-review-return'::text, 'section-review-recheck'::text, 'section-revise-reenter'::text, 'section-review-enter'::text, 'chapter-assemble'::text, 'report-assemble'::text, 'chapter-next'::text, 'level-reopen'::text, 'level-escalate'::text, 'level-redraft'::text, 'report-bind'::text, 'section-loop'::text]))),
    CONSTRAINT ck_phase_transitions_to_phase CHECK ((to_phase = ANY (ARRAY['decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'quest-done'::text, 'paused'::text, 'stopped'::text, 'descent-drain'::text, 'settle'::text, 'corroborate'::text, 'explore'::text, 'survey'::text, 'remediate'::text])))
);


--
-- Name: phases; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.phases (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    quest_id uuid NOT NULL,
    kind text NOT NULL,
    round_no integer DEFAULT 1 NOT NULL,
    attempt_no integer DEFAULT 1 NOT NULL,
    state text DEFAULT 'pending'::text NOT NULL,
    started_at timestamp with time zone,
    ended_at timestamp with time zone,
    wall_timeout_s integer,
    result jsonb,
    frontier_open integer,
    frontier_mass integer,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_phases_attempt CHECK ((attempt_no >= 1)),
    CONSTRAINT ck_phases_frontier_mass CHECK (((frontier_mass IS NULL) OR (frontier_mass >= 0))),
    CONSTRAINT ck_phases_frontier_open CHECK (((frontier_open IS NULL) OR (frontier_open >= 0))),
    CONSTRAINT ck_phases_kind CHECK ((kind = ANY (ARRAY['decompose'::text, 'frontier-build'::text, 'descent'::text, 'synthesis'::text, 'verification'::text, 'descent-drain'::text, 'settle'::text, 'corroborate'::text, 'explore'::text, 'survey'::text, 'remediate'::text]))),
    CONSTRAINT ck_phases_mass_pair CHECK (((frontier_open IS NULL) = (frontier_mass IS NULL))),
    CONSTRAINT ck_phases_round CHECK ((round_no >= 1)),
    CONSTRAINT ck_phases_snapshots_only_after_start CHECK (((frontier_open IS NULL) OR (state = ANY (ARRAY['complete'::text, 'failed'::text])))),
    CONSTRAINT ck_phases_state CHECK ((state = ANY (ARRAY['pending'::text, 'running'::text, 'complete'::text, 'failed'::text]))),
    CONSTRAINT ck_phases_times CHECK (((ended_at IS NULL) OR ((started_at IS NOT NULL) AND (ended_at >= started_at)))),
    CONSTRAINT ck_phases_wall CHECK (((wall_timeout_s IS NULL) OR (wall_timeout_s > 0)))
);


--
-- Name: quest_lifecycle_events; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.quest_lifecycle_events (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    quest_id uuid NOT NULL,
    from_state text NOT NULL,
    to_state text NOT NULL,
    actor text NOT NULL,
    verification_phase_id uuid,
    verification_phase_kind text DEFAULT 'verification'::text NOT NULL,
    verification_phase_state text DEFAULT 'complete'::text NOT NULL,
    claims_at_archive integer,
    evidence_at_archive integer,
    frontier_open_at_archive integer,
    graph_fingerprint character(64),
    occurred_at timestamp with time zone NOT NULL,
    note text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_qle_actor CHECK ((actor = ANY (ARRAY['operator'::text, 'orchestrator'::text]))),
    CONSTRAINT ck_qle_claims_nonneg CHECK (((claims_at_archive IS NULL) OR (claims_at_archive >= 0))),
    CONSTRAINT ck_qle_evidence_nonneg CHECK (((evidence_at_archive IS NULL) OR (evidence_at_archive >= 0))),
    CONSTRAINT ck_qle_from_state CHECK ((from_state = ANY (ARRAY['active'::text, 'paused'::text, 'complete'::text, 'stopped'::text, 'archived'::text]))),
    CONSTRAINT ck_qle_frontier_open_nonneg CHECK (((frontier_open_at_archive IS NULL) OR (frontier_open_at_archive >= 0))),
    CONSTRAINT ck_qle_graph_fingerprint_format CHECK (((graph_fingerprint IS NULL) OR ((graph_fingerprint)::text ~ '^[0-9a-f]{64}$'::text))),
    CONSTRAINT ck_qle_to_state CHECK ((to_state = ANY (ARRAY['active'::text, 'paused'::text, 'complete'::text, 'stopped'::text, 'archived'::text]))),
    CONSTRAINT ck_qle_verification_kind CHECK ((verification_phase_kind = 'verification'::text)),
    CONSTRAINT ck_qle_verification_state CHECK ((verification_phase_state = 'complete'::text)),
    CONSTRAINT ck_quest_lifecycle_archive_counts_pair CHECK (((to_state = 'archived'::text) = ((claims_at_archive IS NOT NULL) AND (evidence_at_archive IS NOT NULL) AND (frontier_open_at_archive IS NOT NULL)))),
    CONSTRAINT ck_quest_lifecycle_archive_fingerprint_pair CHECK (((to_state = 'archived'::text) = (graph_fingerprint IS NOT NULL))),
    CONSTRAINT ck_quest_lifecycle_archive_pair CHECK (((to_state = 'archived'::text) = (verification_phase_id IS NOT NULL))),
    CONSTRAINT ck_quest_lifecycle_transition CHECK ((((((((((((from_state = 'active'::text) AND (to_state = 'paused'::text)) OR ((from_state = 'paused'::text) AND (to_state = 'active'::text))) OR ((from_state = 'active'::text) AND (to_state = 'complete'::text))) OR ((from_state = 'paused'::text) AND (to_state = 'complete'::text))) OR ((from_state = 'active'::text) AND (to_state = 'stopped'::text))) OR ((from_state = 'paused'::text) AND (to_state = 'stopped'::text))) OR ((from_state = 'stopped'::text) AND (to_state = 'active'::text))) OR ((from_state = 'complete'::text) AND (to_state = 'active'::text))) OR ((from_state = 'complete'::text) AND (to_state = 'archived'::text))) OR ((from_state = 'stopped'::text) AND (to_state = 'archived'::text))))
);


--
-- Name: quest_sources; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.quest_sources (
    quest_id uuid NOT NULL,
    source_id uuid NOT NULL,
    user_id uuid NOT NULL,
    added_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: quests; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.quests (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    topic text NOT NULL,
    state text DEFAULT 'active'::text NOT NULL,
    provenance_kind text DEFAULT 'fresh'::text NOT NULL,
    source_quest_id uuid,
    web_call_budget integer NOT NULL,
    token_budget bigint NOT NULL,
    spend_budget_usd numeric(12,4) NOT NULL,
    model_config jsonb DEFAULT '{}'::jsonb NOT NULL,
    process_config jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    awaiting_inference_since timestamp with time zone,
    theta text DEFAULT 'balanced'::text NOT NULL,
    stop text DEFAULT 'scope-complete'::text NOT NULL,
    theta_set_by text DEFAULT 'operator'::text NOT NULL,
    theta_reason text,
    handle text NOT NULL COLLATE pg_catalog."C",
    CONSTRAINT ck_quests_handle CHECK ((handle ~ '^quest-[1-9A-HJ-NP-Za-km-z]{10}$'::text)),
    CONSTRAINT ck_quests_provenance CHECK ((provenance_kind = ANY (ARRAY['fresh'::text, 'from_corpus'::text, 'graph_graft'::text]))),
    CONSTRAINT ck_quests_provenance_pair CHECK (((provenance_kind = 'fresh'::text) = (source_quest_id IS NULL))),
    CONSTRAINT ck_quests_spend_budget CHECK ((spend_budget_usd >= (0)::numeric)),
    CONSTRAINT ck_quests_state CHECK ((state = ANY (ARRAY['active'::text, 'paused'::text, 'complete'::text, 'stopped'::text, 'archived'::text]))),
    CONSTRAINT ck_quests_stop CHECK ((stop = ANY (ARRAY['scope-complete'::text, 'churn'::text]))),
    CONSTRAINT ck_quests_theta CHECK ((theta = ANY (ARRAY['depth'::text, 'balanced'::text, 'breadth'::text]))),
    CONSTRAINT ck_quests_theta_set_by CHECK ((theta_set_by = ANY (ARRAY['model'::text, 'operator'::text]))),
    CONSTRAINT ck_quests_token_budget CHECK ((token_budget >= 0)),
    CONSTRAINT ck_quests_topic_nonempty CHECK ((char_length(btrim(topic)) > 0)),
    CONSTRAINT ck_quests_web_budget CHECK ((web_call_budget >= 0))
);


--
-- Name: report_baselines; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.report_baselines (
    id text NOT NULL COLLATE pg_catalog."C",
    user_id uuid NOT NULL,
    quest_id uuid NOT NULL,
    blob_key text NOT NULL,
    sha256 character(64) NOT NULL,
    created_session_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_report_baselines_blob_key CHECK ((blob_key ~ '^reports/quest-[1-9A-HJ-NP-Za-km-z]{10}/v000-baseline-[1-9A-HJ-NP-Za-km-z]{10}\.md$'::text)),
    CONSTRAINT ck_report_baselines_id CHECK ((id ~ '^baseline-[1-9A-HJ-NP-Za-km-z]{10}$'::text)),
    CONSTRAINT ck_report_baselines_sha CHECK ((sha256 ~ '^[0-9a-f]{64}$'::text))
);


--
-- Name: report_citations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.report_citations (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    quest_id uuid NOT NULL,
    report_version_id text NOT NULL COLLATE pg_catalog."C",
    ordinal integer NOT NULL,
    source_id uuid,
    imported_source_id uuid,
    imported boolean DEFAULT false NOT NULL,
    import_source_quest_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_report_citations_import_pair CHECK (((imported = (imported_source_id IS NOT NULL)) AND (imported = (import_source_quest_id IS NOT NULL)))),
    CONSTRAINT ck_report_citations_ordinal CHECK ((ordinal >= 1)),
    CONSTRAINT ck_report_citations_resource_exactly_one CHECK (((source_id IS NULL) <> (imported_source_id IS NULL)))
);


--
-- Name: report_versions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.report_versions (
    id text NOT NULL COLLATE pg_catalog."C",
    user_id uuid NOT NULL,
    quest_id uuid NOT NULL,
    version_seq integer NOT NULL,
    synthesis_phase_id uuid NOT NULL,
    synthesis_phase_kind text DEFAULT 'synthesis'::text NOT NULL,
    created_session_id uuid NOT NULL,
    model text NOT NULL,
    body_blob_key text NOT NULL,
    body_sha256 character(64) NOT NULL,
    quest_fingerprint character(64) NOT NULL,
    standing boolean DEFAULT false NOT NULL,
    bound_at timestamp with time zone,
    binding_pass text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_report_versions_binding_pair CHECK (((bound_at IS NULL) = (binding_pass IS NULL))),
    CONSTRAINT ck_report_versions_binding_pass_nonempty CHECK (((binding_pass IS NULL) OR (char_length(btrim(binding_pass)) > 0))),
    CONSTRAINT ck_report_versions_body_key CHECK ((body_blob_key ~ '^reports/quest-[1-9A-HJ-NP-Za-km-z]{10}/v[0-9]{3,}-report-[1-9A-HJ-NP-Za-km-z]{10}\.md$'::text)),
    CONSTRAINT ck_report_versions_body_sha CHECK (((body_sha256)::text ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT ck_report_versions_id CHECK ((id ~ '^report-[1-9A-HJ-NP-Za-km-z]{10}$'::text)),
    CONSTRAINT ck_report_versions_model_nonempty CHECK ((char_length(btrim(model)) > 0)),
    CONSTRAINT ck_report_versions_phase_kind CHECK ((synthesis_phase_kind = 'synthesis'::text)),
    CONSTRAINT ck_report_versions_quest_fingerprint CHECK (((quest_fingerprint)::text ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT ck_report_versions_seq CHECK ((version_seq >= 1))
);


--
-- Name: resource_grants; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.resource_grants (
    id uuid DEFAULT uuidv7() NOT NULL,
    owner_user_id uuid NOT NULL,
    source_id uuid NOT NULL,
    grantee_user_id uuid,
    grantee_workspace_id uuid,
    is_public boolean DEFAULT false NOT NULL,
    note text,
    granted_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_resource_grants_grantee_exactly_one CHECK ((((((grantee_user_id IS NOT NULL))::integer + ((grantee_workspace_id IS NOT NULL))::integer) + (is_public)::integer) = 1))
);


--
-- Name: schema_migrations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.schema_migrations (
    filename text NOT NULL
);


--
-- Name: search_results; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.search_results (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    quest_id uuid NOT NULL,
    result_seq integer NOT NULL,
    search_seq integer NOT NULL,
    ord integer NOT NULL,
    url text NOT NULL,
    canonical_url text NOT NULL,
    title text,
    created_session_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_search_results_ord CHECK ((ord >= 1)),
    CONSTRAINT ck_search_results_result_seq CHECK ((result_seq >= 1)),
    CONSTRAINT ck_search_results_search_seq CHECK ((search_seq >= 1)),
    CONSTRAINT ck_search_results_url CHECK ((url ~ '^https?://'::text))
);


--
-- Name: section_defects; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.section_defects (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    quest_id uuid NOT NULL,
    section_draft_id uuid NOT NULL,
    draft_revision integer NOT NULL,
    kind text NOT NULL,
    text text NOT NULL,
    raised_by_phase_id uuid NOT NULL,
    raised_by text NOT NULL,
    resolved_at timestamp with time zone,
    resolution text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_section_defects_kind CHECK ((kind = ANY (ARRAY['citation'::text, 'warrant'::text, 'rival'::text, 'intent'::text, 'prose'::text, 'consistency'::text]))),
    CONSTRAINT ck_section_defects_machine_kinds CHECK (((raised_by = 'machine'::text) OR (kind <> ALL (ARRAY['citation'::text, 'warrant'::text])))),
    CONSTRAINT ck_section_defects_raised_by CHECK ((raised_by = ANY (ARRAY['machine'::text, 'model'::text]))),
    CONSTRAINT ck_section_defects_resolution CHECK ((((resolved_at IS NULL) = (resolution IS NULL)) AND ((resolution IS NULL) OR (resolution = 'superseded'::text)))),
    CONSTRAINT ck_section_defects_revision CHECK ((draft_revision >= 1)),
    CONSTRAINT ck_section_defects_text CHECK ((char_length(btrim(text)) > 0))
);


--
-- Name: section_drafts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.section_drafts (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    quest_id uuid NOT NULL,
    section_question_id uuid,
    section_chapter_id uuid,
    stage_key text,
    deliverable text DEFAULT ''::text NOT NULL,
    working text,
    revision integer NOT NULL,
    accepted_at timestamp with time zone,
    bound_version_id text,
    created_session_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_section_drafts_one_identity CHECK (((((((section_question_id IS NOT NULL))::integer + ((section_chapter_id IS NOT NULL))::integer) + ((stage_key IS NOT NULL))::integer) = 1) AND ((stage_key IS NULL) OR (stage_key ~ '\S'::text)))),
    CONSTRAINT ck_section_drafts_region CHECK (((deliverable ~ '\S'::text) OR (COALESCE(working, ''::text) ~ '\S'::text))),
    CONSTRAINT ck_section_drafts_revision CHECK ((revision >= 1))
);


--
-- Name: serve_receipts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.serve_receipts (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    quest_id uuid NOT NULL,
    session_id uuid NOT NULL,
    source_id uuid NOT NULL,
    byte_start integer NOT NULL,
    byte_end integer NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_serve_receipts_offsets CHECK ((byte_end > byte_start)),
    CONSTRAINT ck_serve_receipts_start CHECK ((byte_start >= 0))
);


--
-- Name: sessions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sessions (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    quest_id uuid NOT NULL,
    phase_id uuid NOT NULL,
    mode text NOT NULL,
    driver text NOT NULL,
    model text NOT NULL,
    transcript_blob_key text,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    ended_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    context_tokens_peak integer,
    purpose text DEFAULT 'phase'::text NOT NULL,
    finalized_at timestamp with time zone,
    CONSTRAINT ck_sessions_driver CHECK ((driver = ANY (ARRAY['orchestrator'::text, 'operator'::text]))),
    CONSTRAINT ck_sessions_finalized CHECK (((finalized_at IS NULL) OR ((purpose = 'briefing'::text) AND (ended_at IS NOT NULL) AND (finalized_at <= ended_at)))),
    CONSTRAINT ck_sessions_mode CHECK ((mode = ANY (ARRAY['autonomous'::text, 'interactive'::text]))),
    CONSTRAINT ck_sessions_model_nonempty CHECK ((char_length(btrim(model)) > 0)),
    CONSTRAINT ck_sessions_purpose CHECK ((purpose = ANY (ARRAY['phase'::text, 'briefing'::text, 'repair'::text, 'operator_write'::text]))),
    CONSTRAINT ck_sessions_purpose_driver CHECK ((((driver = 'orchestrator'::text) AND (purpose = 'phase'::text)) OR ((driver = 'operator'::text) AND (purpose = ANY (ARRAY['briefing'::text, 'repair'::text, 'operator_write'::text]))))),
    CONSTRAINT ck_sessions_times CHECK (((ended_at IS NULL) OR (ended_at >= started_at))),
    CONSTRAINT ck_sessions_transcript_key CHECK ((transcript_blob_key ~ '^sessions/[0-9a-f-]{36}/transcript\.jsonl$'::text))
);


--
-- Name: sources; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sources (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    url text NOT NULL,
    canonical_url text NOT NULL,
    urn text NOT NULL,
    title text NOT NULL,
    role text NOT NULL,
    published_at timestamp with time zone,
    fetched_at timestamp with time zone NOT NULL,
    snapshot_sha256 character(64) NOT NULL,
    raw_sha256 character(64) NOT NULL,
    snapshot_blob_key text GENERATED ALWAYS AS (((('blobs/sha256/'::text || substr((snapshot_sha256)::text, 1, 2)) || '/'::text) || (snapshot_sha256)::text)) STORED,
    raw_blob_key text GENERATED ALWAYS AS (((('blobs/sha256/'::text || substr((raw_sha256)::text, 1, 2)) || '/'::text) || (raw_sha256)::text)) STORED,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    snapshot_byte_count integer NOT NULL,
    independence_kind text DEFAULT 'unknown'::text NOT NULL,
    independence_of uuid,
    independence_set_by text DEFAULT 'unknown'::text NOT NULL,
    CONSTRAINT ck_sources_canonical_url CHECK ((canonical_url ~ '^https?://'::text)),
    CONSTRAINT ck_sources_independence_kind CHECK ((independence_kind = ANY (ARRAY['independent'::text, 'derives-from'::text, 'same-sphere'::text, 'unknown'::text]))),
    CONSTRAINT ck_sources_independence_not_self CHECK (((independence_of IS NULL) OR (independence_of <> id))),
    CONSTRAINT ck_sources_independence_of CHECK (((independence_kind = ANY (ARRAY['derives-from'::text, 'same-sphere'::text])) = (independence_of IS NOT NULL))),
    CONSTRAINT ck_sources_independence_set_by CHECK ((independence_set_by = ANY (ARRAY['unknown'::text, 'model'::text, 'operator'::text]))),
    CONSTRAINT ck_sources_raw_sha CHECK (((raw_sha256)::text ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT ck_sources_role CHECK ((role = ANY (ARRAY['citable'::text, 'agenda'::text]))),
    CONSTRAINT ck_sources_snapshot_bytes CHECK ((snapshot_byte_count > 0)),
    CONSTRAINT ck_sources_snapshot_sha CHECK (((snapshot_sha256)::text ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT ck_sources_title_nonempty CHECK ((char_length(btrim(title)) > 0)),
    CONSTRAINT ck_sources_url CHECK ((url ~ '^https?://'::text)),
    CONSTRAINT ck_sources_urn_format CHECK ((urn ~ '^kb:src:[1-9A-HJ-NP-Za-km-z]{10}$'::text))
);


--
-- Name: stop_rules; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.stop_rules (
    id uuid DEFAULT uuidv7() NOT NULL,
    rule_id text NOT NULL,
    scope text NOT NULL,
    metric text NOT NULL,
    "default" numeric NOT NULL,
    operator text NOT NULL,
    action text NOT NULL,
    provenance text NOT NULL,
    config_key text NOT NULL,
    CONSTRAINT ck_stop_rules_action CHECK ((action = ANY (ARRAY['route-to-synthesis'::text, 'pause-and-present'::text, 'stop-loud'::text, 'adjust'::text]))),
    CONSTRAINT ck_stop_rules_config_key_nonempty CHECK ((char_length(btrim(config_key)) > 0)),
    CONSTRAINT ck_stop_rules_metric_nonempty CHECK ((char_length(btrim(metric)) > 0)),
    CONSTRAINT ck_stop_rules_operator CHECK ((operator = ANY (ARRAY['>='::text, '>'::text, '<='::text, '<'::text]))),
    CONSTRAINT ck_stop_rules_rule_id CHECK ((rule_id ~ '^SR-[0-9]{2}$'::text)),
    CONSTRAINT ck_stop_rules_scope CHECK ((scope = ANY (ARRAY['quest'::text, 'phase'::text])))
);


--
-- Name: subagent_profiles; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.subagent_profiles (
    name text NOT NULL,
    tools jsonb NOT NULL,
    provenance text NOT NULL,
    CONSTRAINT ck_subagent_profiles_name_nonempty CHECK ((char_length(btrim(name)) > 0)),
    CONSTRAINT ck_subagent_profiles_tools CHECK (((jsonb_typeof(tools) = 'array'::text) AND (jsonb_array_length(tools) > 0)))
);


--
-- Name: tool_calls; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tool_calls (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    quest_id uuid NOT NULL,
    session_id uuid NOT NULL,
    seq integer NOT NULL,
    tool text NOT NULL,
    op text,
    args jsonb NOT NULL,
    result jsonb NOT NULL,
    ok boolean NOT NULL,
    error_class text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_tool_calls_error_shape CHECK (((ok AND (error_class IS NULL)) OR ((NOT ok) AND (error_class IS NOT NULL)))),
    CONSTRAINT ck_tool_calls_seq CHECK ((seq >= 1)),
    CONSTRAINT ck_tool_calls_tool_nonempty CHECK ((char_length(btrim(tool)) > 0))
);


--
-- Name: tool_config; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tool_config (
    key text NOT NULL,
    num_value numeric,
    text_value text,
    provenance text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_tool_config_exactly_one CHECK (((num_value IS NULL) <> (text_value IS NULL))),
    CONSTRAINT ck_tool_config_key_nonempty CHECK ((char_length(btrim(key)) > 0)),
    CONSTRAINT ck_tool_config_num_nonneg CHECK (((num_value IS NULL) OR (num_value >= (0)::numeric))),
    CONSTRAINT ck_tool_config_provenance_nonempty CHECK ((char_length(btrim(provenance)) > 0))
);


--
-- Name: usage_events; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.usage_events (
    id uuid DEFAULT uuidv7() NOT NULL,
    user_id uuid NOT NULL,
    quest_id uuid NOT NULL,
    phase_id uuid NOT NULL,
    session_id uuid NOT NULL,
    kind text NOT NULL,
    model text NOT NULL,
    input_tokens integer NOT NULL,
    output_tokens integer NOT NULL,
    cache_read_tokens integer DEFAULT 0 NOT NULL,
    cache_write_tokens integer DEFAULT 0 NOT NULL,
    reasoning_tokens integer DEFAULT 0 NOT NULL,
    seed integer,
    cost_usd numeric(12,6),
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_usage_cache_read CHECK ((cache_read_tokens >= 0)),
    CONSTRAINT ck_usage_cache_write CHECK ((cache_write_tokens >= 0)),
    CONSTRAINT ck_usage_cost CHECK (((cost_usd IS NULL) OR (cost_usd >= (0)::numeric))),
    CONSTRAINT ck_usage_input CHECK ((input_tokens >= 0)),
    CONSTRAINT ck_usage_kind CHECK ((kind = ANY (ARRAY['llm'::text, 'embedding'::text]))),
    CONSTRAINT ck_usage_model_nonempty CHECK ((char_length(btrim(model)) > 0)),
    CONSTRAINT ck_usage_output CHECK ((output_tokens >= 0)),
    CONSTRAINT ck_usage_reasoning CHECK ((reasoning_tokens >= 0)),
    CONSTRAINT ck_usage_seed CHECK (((seed IS NULL) OR (seed >= 0)))
);


--
-- Name: tw_cache_wall; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.tw_cache_wall AS
 SELECT session_id,
    user_id,
    quest_id,
    count(*) AS uncacheable_high_context_turns,
    max(input_tokens) AS max_input_tokens
   FROM public.usage_events ue
  WHERE ((kind = 'llm'::text) AND (input_tokens >= 205000) AND (cache_read_tokens = 0))
  GROUP BY session_id, user_id, quest_id
 HAVING (count(*) >= 3);


--
-- Name: tw_churn; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.tw_churn AS
 WITH runs AS (
         SELECT tc.session_id,
            tc.seq,
            tc.ok,
            (row_number() OVER (PARTITION BY tc.session_id ORDER BY tc.seq) - row_number() OVER (PARTITION BY tc.session_id, tc.ok ORDER BY tc.seq)) AS grp
           FROM public.tool_calls tc
        )
 SELECT session_id,
    count(*) AS consecutive_failures,
    min(seq) AS first_seq,
    max(seq) AS last_seq
   FROM runs r
  WHERE (ok = false)
  GROUP BY session_id, grp
 HAVING (count(*) >= 10);


--
-- Name: tw_context_blowout; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.tw_context_blowout AS
 SELECT session_id,
    user_id,
    quest_id,
    count(*) AS non_sliced_read_refusals
   FROM public.tool_calls tc
  WHERE ((ok = false) AND (error_class = 'non_sliced_read'::text))
  GROUP BY session_id, user_id, quest_id
 HAVING (count(*) >= 3);


--
-- Name: tw_empty_storm; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.tw_empty_storm AS
 SELECT phase_id,
    quest_id,
    user_id,
    count(*) AS empty_completions
   FROM public.usage_events ue
  WHERE ((kind = 'llm'::text) AND (input_tokens > 0) AND (output_tokens = 0))
  GROUP BY phase_id, quest_id, user_id
 HAVING (count(*) >= 3);


--
-- Name: v_quest_graph_fingerprint; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_quest_graph_fingerprint AS
 SELECT id AS quest_id,
    encode(sha256(convert_to((((((((((((((((((('kquest-graph-fingerprint/1'::text || chr(10)) || 'corpus:'::text) || COALESCE(( SELECT string_agg(((
                CASE
                    WHEN (qs.source_id IS NULL) THEN 'N'::text
                    ELSE ((('S'::text || octet_length(convert_to((qs.source_id)::text, 'UTF8'::name))) || ':'::text) || (qs.source_id)::text)
                END || ';'::text) ||
                CASE
                    WHEN (qs.added_at IS NULL) THEN 'N'::text
                    ELSE ((('S'::text || octet_length(convert_to((EXTRACT(epoch FROM qs.added_at))::text, 'UTF8'::name))) || ':'::text) || (EXTRACT(epoch FROM qs.added_at))::text)
                END), chr(10) ORDER BY qs.source_id) AS string_agg
           FROM public.quest_sources qs
          WHERE (qs.quest_id = q.id)), ''::text)) || chr(10)) || 'claims:'::text) || COALESCE(( SELECT string_agg(((((((((((((('S'::text || octet_length(convert_to((c.quest_seq)::text, 'UTF8'::name))) || ':'::text) || (c.quest_seq)::text) || ';'::text) ||
                CASE
                    WHEN (c.id IS NULL) THEN 'N'::text
                    ELSE ((('S'::text || octet_length(convert_to((c.id)::text, 'UTF8'::name))) || ':'::text) || (c.id)::text)
                END) || ';'::text) ||
                CASE
                    WHEN (c.canonical_text IS NULL) THEN 'N'::text
                    ELSE ((('S'::text || octet_length(convert_to(c.canonical_text, 'UTF8'::name))) || ':'::text) || c.canonical_text)
                END) || ';'::text) ||
                CASE
                    WHEN (c.terminal_type IS NULL) THEN 'N'::text
                    ELSE ((('S'::text || octet_length(convert_to(c.terminal_type, 'UTF8'::name))) || ':'::text) || c.terminal_type)
                END) || ';'::text) ||
                CASE
                    WHEN (c.terminal_basis IS NULL) THEN 'N'::text
                    ELSE ((('S'::text || octet_length(convert_to(c.terminal_basis, 'UTF8'::name))) || ':'::text) || c.terminal_basis)
                END) || ';'::text) ||
                CASE
                    WHEN (c.origin_quest_id IS NULL) THEN 'N'::text
                    ELSE ((('S'::text || octet_length(convert_to((c.origin_quest_id)::text, 'UTF8'::name))) || ':'::text) || (c.origin_quest_id)::text)
                END), chr(10) ORDER BY c.quest_seq, c.id) AS string_agg
           FROM public.claims c
          WHERE (c.quest_id = q.id)), ''::text)) || chr(10)) || 'evidence:'::text) || COALESCE(( SELECT string_agg(((((((((((((((
                CASE
                    WHEN (e.id IS NULL) THEN 'N'::text
                    ELSE ((('S'::text || octet_length(convert_to((e.id)::text, 'UTF8'::name))) || ':'::text) || (e.id)::text)
                END || ';'::text) ||
                CASE
                    WHEN (e.source_id IS NULL) THEN 'N'::text
                    ELSE ((('S'::text || octet_length(convert_to((e.source_id)::text, 'UTF8'::name))) || ':'::text) || (e.source_id)::text)
                END) || ';'::text) || 'S'::text) || octet_length(convert_to((e.byte_start)::text, 'UTF8'::name))) || ':'::text) || (e.byte_start)::text) || ';'::text) || 'S'::text) || octet_length(convert_to((e.byte_end)::text, 'UTF8'::name))) || ':'::text) || (e.byte_end)::text) || ';'::text) ||
                CASE
                    WHEN (e.reading IS NULL) THEN 'N'::text
                    ELSE ((('S'::text || octet_length(convert_to(e.reading, 'UTF8'::name))) || ':'::text) || e.reading)
                END), chr(10) ORDER BY e.source_id, e.byte_start, e.byte_end, e.id) AS string_agg
           FROM public.evidence e
          WHERE (e.quest_id = q.id)), ''::text)) || chr(10)) || 'edges:'::text) || COALESCE(( SELECT string_agg((((((((((
                CASE
                    WHEN (ee.evidence_id IS NULL) THEN 'N'::text
                    ELSE ((('S'::text || octet_length(convert_to((ee.evidence_id)::text, 'UTF8'::name))) || ':'::text) || (ee.evidence_id)::text)
                END || ';'::text) ||
                CASE
                    WHEN (ee.relation IS NULL) THEN 'N'::text
                    ELSE ((('S'::text || octet_length(convert_to(ee.relation, 'UTF8'::name))) || ':'::text) || ee.relation)
                END) || ';'::text) ||
                CASE
                    WHEN (ee.claim_id IS NULL) THEN 'N'::text
                    ELSE ((('S'::text || octet_length(convert_to((ee.claim_id)::text, 'UTF8'::name))) || ':'::text) || (ee.claim_id)::text)
                END) || ';'::text) || 'S'::text) || octet_length(convert_to((ee."position")::text, 'UTF8'::name))) || ':'::text) || (ee."position")::text), chr(10) ORDER BY ee.evidence_id, ee.relation, ee."position") AS string_agg
           FROM public.evidence_edges ee
          WHERE (ee.quest_id = q.id)), ''::text)) || chr(10)) || 'derivations:'::text) || COALESCE(( SELECT string_agg((((((((
                CASE
                    WHEN (cd.claim_id IS NULL) THEN 'N'::text
                    ELSE ((('S'::text || octet_length(convert_to((cd.claim_id)::text, 'UTF8'::name))) || ':'::text) || (cd.claim_id)::text)
                END || ';'::text) ||
                CASE
                    WHEN (cd.parent_claim_id IS NULL) THEN 'N'::text
                    ELSE ((('S'::text || octet_length(convert_to((cd.parent_claim_id)::text, 'UTF8'::name))) || ':'::text) || (cd.parent_claim_id)::text)
                END) || ';'::text) || 'S'::text) || octet_length(convert_to((cd."position")::text, 'UTF8'::name))) || ':'::text) || (cd."position")::text), chr(10) ORDER BY cd.claim_id, cd."position") AS string_agg
           FROM public.claim_derivations cd
          WHERE (cd.quest_id = q.id)), ''::text)) || chr(10)) || 'frontier:'::text) || COALESCE(( SELECT string_agg(((((((((((((((((
                CASE
                    WHEN (f.claim_id IS NULL) THEN 'N'::text
                    ELSE ((('S'::text || octet_length(convert_to((f.claim_id)::text, 'UTF8'::name))) || ':'::text) || (f.claim_id)::text)
                END || ';'::text) ||
                CASE
                    WHEN (f.need IS NULL) THEN 'N'::text
                    ELSE ((('S'::text || octet_length(convert_to(f.need, 'UTF8'::name))) || ':'::text) || f.need)
                END) || ';'::text) || 'S'::text) || octet_length(convert_to((f.uncertainty)::text, 'UTF8'::name))) || ':'::text) || (f.uncertainty)::text) || ';'::text) || 'S'::text) || octet_length(convert_to((f.relevance)::text, 'UTF8'::name))) || ':'::text) || (f.relevance)::text) || ';'::text) ||
                CASE
                    WHEN (f.state IS NULL) THEN 'N'::text
                    ELSE ((('S'::text || octet_length(convert_to(f.state, 'UTF8'::name))) || ':'::text) || f.state)
                END) || ';'::text) ||
                CASE
                    WHEN (f.closure_type IS NULL) THEN 'N'::text
                    ELSE ((('S'::text || octet_length(convert_to(f.closure_type, 'UTF8'::name))) || ':'::text) || f.closure_type)
                END), chr(10) ORDER BY f.need) AS string_agg
           FROM public.frontier_entries f
          WHERE (f.quest_id = q.id)), ''::text)), 'UTF8'::name)), 'hex'::text) AS graph_fingerprint
   FROM public.quests q;


--
-- Name: tw_fingerprint_drift; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.tw_fingerprint_drift AS
 SELECT rv.quest_id,
    rv.user_id,
    'report_pin'::text AS pin_kind,
    rv.version_seq,
    rv.id AS report_version_id,
    rv.quest_fingerprint AS pinned_fingerprint,
    fp.graph_fingerprint AS live_fingerprint
   FROM (public.report_versions rv
     JOIN public.v_quest_graph_fingerprint fp ON ((fp.quest_id = rv.quest_id)))
  WHERE ((rv.quest_fingerprint)::text <> fp.graph_fingerprint)
UNION ALL
 SELECT e.quest_id,
    e.user_id,
    'archive_pin'::text AS pin_kind,
    NULL::integer AS version_seq,
    NULL::text AS report_version_id,
    e.graph_fingerprint AS pinned_fingerprint,
    fp.graph_fingerprint AS live_fingerprint
   FROM (public.quest_lifecycle_events e
     JOIN public.v_quest_graph_fingerprint fp ON ((fp.quest_id = e.quest_id)))
  WHERE ((e.to_state = 'archived'::text) AND ((e.graph_fingerprint)::text <> fp.graph_fingerprint));


--
-- Name: v_canonical_claims; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_canonical_claims AS
 SELECT user_id,
    canonical_text,
    terminal_type,
    array_agg(id ORDER BY quest_id, id) AS member_claim_ids,
    count(DISTINCT quest_id) AS quest_count,
    min(created_at) AS first_seen,
    max(created_at) AS latest_seen,
    (count(*) FILTER (WHERE (terminal_type IS NOT NULL)) OVER (PARTITION BY user_id, canonical_text) > 1) AS type_divergent
   FROM public.claims c
  GROUP BY user_id, canonical_text, terminal_type;


--
-- Name: tw_hub_divergence; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.tw_hub_divergence AS
 SELECT user_id,
    canonical_text,
    terminal_type,
    member_claim_ids,
    quest_count,
    first_seen,
    latest_seen
   FROM public.v_canonical_claims v
  WHERE type_divergent;


--
-- Name: tw_missing_spend; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.tw_missing_spend AS
 SELECT s.id AS session_id,
    s.user_id,
    s.quest_id,
    s.phase_id,
    count(tc.id) AS tool_calls
   FROM (public.sessions s
     JOIN public.tool_calls tc ON ((tc.session_id = s.id)))
  WHERE ((s.ended_at IS NOT NULL) AND (NOT (EXISTS ( SELECT 1
           FROM public.usage_events ue
          WHERE ((ue.session_id = s.id) AND (ue.kind = 'llm'::text))))))
  GROUP BY s.id, s.user_id, s.quest_id, s.phase_id;


--
-- Name: tw_repetition; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.tw_repetition AS
 WITH marked AS (
         SELECT tc.session_id,
            tc.seq,
            tc.tool,
            tc.op,
            ((((tc.tool || '|'::text) || COALESCE(tc.op, ''::text)) || '|'::text) || (tc.args)::text) AS body,
            (((((tc.tool || '|'::text) || COALESCE(tc.op, ''::text)) || '|'::text) || (tc.args)::text) IS DISTINCT FROM lag(((((tc.tool || '|'::text) || COALESCE(tc.op, ''::text)) || '|'::text) || (tc.args)::text)) OVER (PARTITION BY tc.session_id ORDER BY tc.seq)) AS run_start
           FROM public.tool_calls tc
        ), runs AS (
         SELECT marked.session_id,
            marked.seq,
            marked.tool,
            marked.op,
            marked.body,
            sum((marked.run_start)::integer) OVER (PARTITION BY marked.session_id ORDER BY marked.seq) AS grp
           FROM marked
        )
 SELECT session_id,
    tool,
    op,
    count(*) AS consecutive_identical,
    min(seq) AS first_seq,
    max(seq) AS last_seq
   FROM runs
  GROUP BY session_id, grp, tool, op
 HAVING (count(*) >= 3);


--
-- Name: tw_rotation; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.tw_rotation AS
 SELECT id AS phase_id,
    user_id,
    quest_id,
    kind,
    round_no,
    attempt_no,
    state
   FROM public.phases p
  WHERE ((attempt_no > 3) AND (state = ANY (ARRAY['pending'::text, 'running'::text, 'failed'::text])));


--
-- Name: tw_shape_storm; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.tw_shape_storm AS
 SELECT session_id,
    user_id,
    quest_id,
    count(*) AS shape_errors
   FROM public.tool_calls tc
  WHERE (error_class = ANY (ARRAY['unknown_tool'::text, 'tool_arguments_failure'::text]))
  GROUP BY session_id, user_id, quest_id
 HAVING (count(*) >= 3);


--
-- Name: tw_size_ceiling; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.tw_size_ceiling AS
 SELECT s.id AS session_id,
    s.user_id,
    s.quest_id,
    s.phase_id,
    s.model,
    s.context_tokens_peak,
    p.window_tokens,
        CASE
            WHEN (s.context_tokens_peak >= p.window_tokens) THEN 'hard'::text
            ELSE 'warn'::text
        END AS band
   FROM (public.sessions s
     JOIN LATERAL ( SELECT (pp.context_window -
                CASE
                    WHEN ((pp.max_tokens IS NOT NULL) AND (pp.max_tokens < pp.context_window)) THEN pp.max_tokens
                    ELSE 0
                END) AS window_tokens
           FROM public.llm_providers pp
          WHERE (pp.model_id = s.model)
         LIMIT 1) p ON (true))
  WHERE ((s.context_tokens_peak IS NOT NULL) AND ((s.context_tokens_peak)::numeric >= (0.9 * (p.window_tokens)::numeric)));


--
-- Name: tw_slowstall; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.tw_slowstall AS
 SELECT s.id AS session_id,
    s.user_id,
    s.quest_id,
    s.phase_id,
    s.model,
    s.started_at,
    w.window_events,
    w.window_bytes
   FROM (public.sessions s
     JOIN LATERAL ( SELECT count(*) AS window_events,
            COALESCE(sum((octet_length((tc.args)::text) + octet_length((tc.result)::text))), (0)::bigint) AS window_bytes
           FROM public.tool_calls tc
          WHERE ((tc.session_id = s.id) AND (tc.created_at > (now() - '00:20:00'::interval)))) w ON (true))
  WHERE ((s.ended_at IS NULL) AND (w.window_events >= 1) AND (w.window_bytes < 100));


--
-- Name: tw_wedge; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.tw_wedge AS
 WITH lastev AS (
         SELECT s_1.id AS session_id,
            GREATEST(s_1.started_at, COALESCE(( SELECT max(tc.created_at) AS max
                   FROM public.tool_calls tc
                  WHERE (tc.session_id = s_1.id)), s_1.started_at), COALESCE(( SELECT max(ue.created_at) AS max
                   FROM public.usage_events ue
                  WHERE (ue.session_id = s_1.id)), s_1.started_at)) AS last_event_at
           FROM public.sessions s_1
        )
 SELECT s.id AS session_id,
    s.user_id,
    s.quest_id,
    s.phase_id,
    s.model,
    s.started_at,
    l.last_event_at,
    (EXTRACT(epoch FROM (now() - l.last_event_at)))::bigint AS last_event_age_s,
    t.tool AS last_tool,
    t.ok AS last_tool_ok
   FROM ((public.sessions s
     JOIN lastev l ON ((l.session_id = s.id)))
     LEFT JOIN LATERAL ( SELECT tc.tool,
            tc.ok
           FROM public.tool_calls tc
          WHERE (tc.session_id = s.id)
          ORDER BY tc.created_at DESC, tc.seq DESC
         LIMIT 1) t ON (true))
  WHERE ((s.ended_at IS NULL) AND (l.last_event_at < (now() - '00:20:00'::interval)));


--
-- Name: users; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.users (
    id uuid DEFAULT uuidv7() NOT NULL,
    handle text NOT NULL,
    display_name text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    github_uid text DEFAULT ''::text NOT NULL,
    username text DEFAULT ''::text NOT NULL,
    name text,
    email text,
    avatar_url text,
    updated_at timestamp with time zone,
    CONSTRAINT ck_users_handle CHECK ((handle ~ '^[a-z0-9][a-z0-9_-]{1,31}$'::text))
);


--
-- Name: v_claim_closure; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_claim_closure AS
 SELECT quest_id,
    id AS claim_id,
    quest_seq,
    canonical_text,
    (terminal_type IS NOT NULL) AS has_terminal,
    terminal_type,
    ( SELECT count(*) AS count
           FROM public.claim_derivations d
          WHERE (d.claim_id = c.id)) AS derives_from_count,
    ( SELECT count(*) AS count
           FROM public.evidence_edges ee
          WHERE (ee.claim_id = c.id)) AS evidence_count,
    ( SELECT count(*) AS count
           FROM public.frontier_entries f
          WHERE ((f.claim_id = c.id) AND (f.state = 'open'::text))) AS open_frontier_count,
    ((terminal_type IS NULL) AND (NOT (EXISTS ( SELECT 1
           FROM public.claim_derivations d
          WHERE (d.claim_id = c.id)))) AND (NOT (EXISTS ( SELECT 1
           FROM public.frontier_entries f
          WHERE ((f.claim_id = c.id) AND (f.state = 'open'::text)))))) AS bare
   FROM public.claims c;


--
-- Name: v_unmined_sources; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_unmined_sources AS
 SELECT qs.quest_id,
    qs.source_id,
    s.urn,
    s.title
   FROM (public.quest_sources qs
     JOIN public.sources s ON (((s.id = qs.source_id) AND (s.user_id = qs.user_id))))
  WHERE ((s.role = ANY (ARRAY['citable'::text, 'agenda'::text])) AND (NOT (EXISTS ( SELECT 1
           FROM public.evidence e
          WHERE ((e.source_id = qs.source_id) AND (e.quest_id = qs.quest_id))))));


--
-- Name: v_decompose_remaining; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_decompose_remaining AS
 SELECT quest_id,
    count(*) AS unmined_citable
   FROM public.v_unmined_sources
  GROUP BY quest_id;


--
-- Name: v_frontier_open; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_frontier_open AS
 SELECT f.quest_id,
    f.id AS entry_id,
    f.claim_id,
    c.quest_seq AS claim_seq,
    f.need,
    f.uncertainty,
    f.relevance,
    (f.uncertainty * f.relevance) AS mass,
    f.spawned_by_phase_id,
    f.opened_at
   FROM (public.frontier_entries f
     LEFT JOIN public.claims c ON (((c.id = f.claim_id) AND (c.quest_id = f.quest_id))))
  WHERE (f.state = 'open'::text)
  ORDER BY f.quest_id, (f.uncertainty * f.relevance) DESC, c.quest_seq, f.id;


--
-- Name: v_frontier_mass; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_frontier_mass AS
 SELECT quest_id,
    count(*) AS open_entries,
    COALESCE(sum(mass), (0)::bigint) AS mass
   FROM public.v_frontier_open
  GROUP BY quest_id;


--
-- Name: v_path_status; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_path_status AS
 WITH RECURSIVE walk(root_id, node_id, terminal_type) AS (
         SELECT c_1.id,
            d.parent_claim_id,
            p.terminal_type
           FROM ((public.claims c_1
             JOIN public.claim_derivations d ON ((d.claim_id = c_1.id)))
             JOIN public.claims p ON ((p.id = d.parent_claim_id)))
        UNION
         SELECT w.root_id,
            d.parent_claim_id,
            p.terminal_type
           FROM ((walk w
             JOIN public.claim_derivations d ON ((d.claim_id = w.node_id)))
             JOIN public.claims p ON ((p.id = d.parent_claim_id)))
        ), leaves AS (
         SELECT w.root_id,
            w.node_id,
                CASE
                    WHEN (w.terminal_type IS NOT NULL) THEN 'terminal'::text
                    WHEN (EXISTS ( SELECT 1
                       FROM public.frontier_entries f
                      WHERE ((f.claim_id = w.node_id) AND (f.state = 'open'::text)))) THEN 'pending'::text
                    ELSE 'dangling'::text
                END AS kind
           FROM walk w
          WHERE (NOT (EXISTS ( SELECT 1
                   FROM public.claim_derivations d2
                  WHERE (d2.claim_id = w.node_id))))
        ), tallied AS (
         SELECT l.root_id,
            count(*) AS leaf_count,
            count(*) FILTER (WHERE (l.kind = 'terminal'::text)) AS terminal_leaf_count,
            count(*) FILTER (WHERE (l.kind = 'dangling'::text)) AS dangling_count,
            count(*) FILTER (WHERE (l.kind = 'pending'::text)) AS pending_count
           FROM leaves l
          GROUP BY l.root_id
        ), roots AS (
         SELECT DISTINCT walk.root_id
           FROM walk
        )
 SELECT c.quest_id,
    c.id AS claim_id,
    c.quest_seq,
    (c.terminal_type IS NOT NULL) AS has_terminal,
    ((c.terminal_type IS NULL) AND (r.root_id IS NOT NULL)) AS derived_arm,
    COALESCE(t.leaf_count, (0)::bigint) AS leaf_count,
    COALESCE(t.terminal_leaf_count, (0)::bigint) AS terminal_leaf_count,
    COALESCE(t.dangling_count, (0)::bigint) AS dangling_count,
    COALESCE(t.pending_count, (0)::bigint) AS pending_count,
    ((c.terminal_type IS NULL) AND (r.root_id IS NOT NULL) AND (COALESCE(t.leaf_count, (0)::bigint) = 0)) AS cyclic,
    ((c.terminal_type IS NULL) AND (r.root_id IS NOT NULL) AND (COALESCE(t.leaf_count, (0)::bigint) > 0) AND (t.leaf_count = t.terminal_leaf_count)) AS path_closed
   FROM ((public.claims c
     LEFT JOIN roots r ON ((r.root_id = c.id)))
     LEFT JOIN tallied t ON ((t.root_id = c.id)));


--
-- Name: v_quest_lineage; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_quest_lineage AS
 WITH RECURSIVE lin(quest_id, ancestor_quest_id, via_provenance_kind, depth) AS (
         SELECT q_1.id,
            q_1.source_quest_id,
            q_1.provenance_kind,
            1 AS "?column?"
           FROM public.quests q_1
          WHERE (q_1.source_quest_id IS NOT NULL)
        UNION ALL
         SELECT l.quest_id,
            q2.source_quest_id,
            q2.provenance_kind,
            (l.depth + 1)
           FROM (lin l
             JOIN public.quests q2 ON ((q2.id = l.ancestor_quest_id)))
          WHERE ((q2.source_quest_id IS NOT NULL) AND (l.depth < 20))
        )
 SELECT lin.quest_id,
    q.topic,
    lin.ancestor_quest_id,
    qa.topic AS ancestor_topic,
    lin.via_provenance_kind,
    lin.depth
   FROM ((lin
     JOIN public.quests q ON ((q.id = lin.quest_id)))
     JOIN public.quests qa ON ((qa.id = lin.ancestor_quest_id)));


--
-- Name: v_question; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_question AS
 WITH RECURSIVE ranked AS (
         SELECT f.id,
            f.quest_id,
            f.claim_id,
            f.parent_id,
            f.chapter_id,
            f.chapter_set_by,
            f.chapter_reason,
            f.expansion_kind,
            f.expansion_set_by,
            f.expansion_reason,
            f.need,
            f.uncertainty,
            f.relevance,
            (f.uncertainty * f.relevance) AS mass,
            f.state,
            f.opened_at,
            f.closed_at,
            f.closure_type,
            f.spawned_by_phase_id,
            row_number() OVER (PARTITION BY f.quest_id ORDER BY f.opened_at, f.id) AS question_seq
           FROM public.frontier_entries f
        ), tree(id, quest_id, parent_id, root_question_id, root_chapter_id, depth, path) AS (
         SELECT r_1.id,
            r_1.quest_id,
            r_1.parent_id,
            r_1.id,
            r_1.chapter_id,
                CASE
                    WHEN (r_1.chapter_id IS NULL) THEN 0
                    ELSE 1
                END AS "case",
            ARRAY[r_1.id] AS "array"
           FROM ranked r_1
          WHERE (r_1.parent_id IS NULL)
        UNION ALL
         SELECT r_1.id,
            r_1.quest_id,
            r_1.parent_id,
            t_1.root_question_id,
            t_1.root_chapter_id,
            (t_1.depth + 1),
            (t_1.path || r_1.id)
           FROM (ranked r_1
             JOIN tree t_1 ON ((r_1.parent_id = t_1.id)))
          WHERE (NOT (r_1.id = ANY (t_1.path)))
        )
 SELECT r.id,
    r.quest_id,
    r.claim_id,
    c.quest_seq AS claim_seq,
    r.need,
    r.uncertainty,
    r.relevance,
    r.mass,
    r.state,
    r.opened_at,
    r.closed_at,
    r.closure_type,
    r.spawned_by_phase_id,
    r.chapter_id,
    r.chapter_set_by,
    r.chapter_reason,
    r.parent_id,
    p.question_seq AS parent_seq,
    r.expansion_kind,
    r.expansion_set_by,
    r.expansion_reason,
    r.question_seq,
    t.root_question_id,
    rq.question_seq AS root_seq,
    t.root_chapter_id,
    ch."position" AS root_chapter_position,
    ch.title AS root_chapter_title,
    t.depth
   FROM (((((ranked r
     JOIN tree t ON ((t.id = r.id)))
     LEFT JOIN public.claims c ON (((c.id = r.claim_id) AND (c.quest_id = r.quest_id))))
     LEFT JOIN ranked p ON ((p.id = r.parent_id)))
     LEFT JOIN ranked rq ON ((rq.id = t.root_question_id)))
     LEFT JOIN public.chapters ch ON (((ch.id = t.root_chapter_id) AND (ch.quest_id = r.quest_id))))
  ORDER BY r.quest_id, t.depth, r.opened_at, r.id;


--
-- Name: v_resource_visibility; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_resource_visibility AS
 SELECT 'source'::text AS resource_kind,
    source_id AS resource_id,
    owner_user_id,
        CASE
            WHEN bool_or(is_public) THEN 'public'::text
            WHEN (count(grantee_workspace_id) > 0) THEN 'workspace'::text
            ELSE 'shared'::text
        END AS effective_scope
   FROM public.resource_grants rg
  GROUP BY source_id, owner_user_id;


--
-- Name: web_providers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.web_providers (
    id uuid DEFAULT uuidv7() NOT NULL,
    name text NOT NULL,
    base_url text NOT NULL,
    api_key_ref text,
    params jsonb,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_web_providers_api_key_ref CHECK (((api_key_ref IS NULL) OR (api_key_ref ~ '^env:[A-Za-z_][A-Za-z0-9_]*$'::text))),
    CONSTRAINT ck_web_providers_base_url_http CHECK ((base_url ~ '^https?://'::text)),
    CONSTRAINT ck_web_providers_base_url_nonempty CHECK ((char_length(btrim(base_url)) > 0)),
    CONSTRAINT ck_web_providers_name_nonempty CHECK ((char_length(btrim(name)) > 0))
);


--
-- Name: workspace_members; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.workspace_members (
    workspace_id uuid NOT NULL,
    user_id uuid NOT NULL,
    joined_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: workspaces; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.workspaces (
    id uuid DEFAULT uuidv7() NOT NULL,
    name text NOT NULL,
    created_by_user_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_workspaces_name CHECK ((name ~ '^[a-z0-9][a-z0-9-]{0,63}$'::text))
);


--
-- Name: briefing_turns briefing_turns_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.briefing_turns
    ADD CONSTRAINT briefing_turns_pkey PRIMARY KEY (id);


--
-- Name: cap_records cap_records_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cap_records
    ADD CONSTRAINT cap_records_pkey PRIMARY KEY (id);


--
-- Name: chapter_builds chapter_builds_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chapter_builds
    ADD CONSTRAINT chapter_builds_pkey PRIMARY KEY (id);


--
-- Name: chapter_claims chapter_claims_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chapter_claims
    ADD CONSTRAINT chapter_claims_pkey PRIMARY KEY (id);


--
-- Name: chapters chapters_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chapters
    ADD CONSTRAINT chapters_pkey PRIMARY KEY (id);


--
-- Name: chunk_strategies chunk_strategies_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chunk_strategies
    ADD CONSTRAINT chunk_strategies_pkey PRIMARY KEY (id);


--
-- Name: chunks chunks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chunks
    ADD CONSTRAINT chunks_pkey PRIMARY KEY (id);


--
-- Name: claim_derivations claim_derivations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.claim_derivations
    ADD CONSTRAINT claim_derivations_pkey PRIMARY KEY (id);


--
-- Name: claims claims_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.claims
    ADD CONSTRAINT claims_pkey PRIMARY KEY (id);


--
-- Name: conflicts conflicts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conflicts
    ADD CONSTRAINT conflicts_pkey PRIMARY KEY (id);


--
-- Name: documents documents_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.documents
    ADD CONSTRAINT documents_pkey PRIMARY KEY (id);


--
-- Name: emb_bge_m3_1024 emb_bge_m3_1024_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.emb_bge_m3_1024
    ADD CONSTRAINT emb_bge_m3_1024_pkey PRIMARY KEY (id);


--
-- Name: emb_minilm_ab_384 emb_minilm_ab_384_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.emb_minilm_ab_384
    ADD CONSTRAINT emb_minilm_ab_384_pkey PRIMARY KEY (id);


--
-- Name: embed_jobs embed_jobs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.embed_jobs
    ADD CONSTRAINT embed_jobs_pkey PRIMARY KEY (id);


--
-- Name: embedding_models embedding_models_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.embedding_models
    ADD CONSTRAINT embedding_models_pkey PRIMARY KEY (id);


--
-- Name: engine_config engine_config_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.engine_config
    ADD CONSTRAINT engine_config_pkey PRIMARY KEY (key);


--
-- Name: evidence_edges evidence_edges_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.evidence_edges
    ADD CONSTRAINT evidence_edges_pkey PRIMARY KEY (id);


--
-- Name: evidence evidence_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.evidence
    ADD CONSTRAINT evidence_pkey PRIMARY KEY (id);


--
-- Name: frontier_entries frontier_entries_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.frontier_entries
    ADD CONSTRAINT frontier_entries_pkey PRIMARY KEY (id);


--
-- Name: ladder_passes ladder_passes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ladder_passes
    ADD CONSTRAINT ladder_passes_pkey PRIMARY KEY (id);


--
-- Name: llm_providers llm_providers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.llm_providers
    ADD CONSTRAINT llm_providers_pkey PRIMARY KEY (id);


--
-- Name: phase_transitions phase_transitions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.phase_transitions
    ADD CONSTRAINT phase_transitions_pkey PRIMARY KEY (id);


--
-- Name: phases phases_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.phases
    ADD CONSTRAINT phases_pkey PRIMARY KEY (id);


--
-- Name: conflict_sources pk_conflict_sources; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conflict_sources
    ADD CONSTRAINT pk_conflict_sources PRIMARY KEY (conflict_id, source_id);


--
-- Name: quest_sources pk_quest_sources; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.quest_sources
    ADD CONSTRAINT pk_quest_sources PRIMARY KEY (quest_id, source_id);


--
-- Name: workspace_members pk_workspace_members; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.workspace_members
    ADD CONSTRAINT pk_workspace_members PRIMARY KEY (workspace_id, user_id);


--
-- Name: quest_lifecycle_events quest_lifecycle_events_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.quest_lifecycle_events
    ADD CONSTRAINT quest_lifecycle_events_pkey PRIMARY KEY (id);


--
-- Name: quests quests_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.quests
    ADD CONSTRAINT quests_pkey PRIMARY KEY (id);


--
-- Name: report_baselines report_baselines_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.report_baselines
    ADD CONSTRAINT report_baselines_pkey PRIMARY KEY (id);


--
-- Name: report_citations report_citations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.report_citations
    ADD CONSTRAINT report_citations_pkey PRIMARY KEY (id);


--
-- Name: report_versions report_versions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.report_versions
    ADD CONSTRAINT report_versions_pkey PRIMARY KEY (id);


--
-- Name: resource_grants resource_grants_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.resource_grants
    ADD CONSTRAINT resource_grants_pkey PRIMARY KEY (id);


--
-- Name: schema_migrations schema_migrations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.schema_migrations
    ADD CONSTRAINT schema_migrations_pkey PRIMARY KEY (filename);


--
-- Name: search_results search_results_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.search_results
    ADD CONSTRAINT search_results_pkey PRIMARY KEY (id);


--
-- Name: section_defects section_defects_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.section_defects
    ADD CONSTRAINT section_defects_pkey PRIMARY KEY (id);


--
-- Name: section_drafts section_drafts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.section_drafts
    ADD CONSTRAINT section_drafts_pkey PRIMARY KEY (id);


--
-- Name: serve_receipts serve_receipts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.serve_receipts
    ADD CONSTRAINT serve_receipts_pkey PRIMARY KEY (id);


--
-- Name: sessions sessions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sessions
    ADD CONSTRAINT sessions_pkey PRIMARY KEY (id);


--
-- Name: sources sources_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sources
    ADD CONSTRAINT sources_pkey PRIMARY KEY (id);


--
-- Name: stop_rules stop_rules_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stop_rules
    ADD CONSTRAINT stop_rules_pkey PRIMARY KEY (id);


--
-- Name: subagent_profiles subagent_profiles_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subagent_profiles
    ADD CONSTRAINT subagent_profiles_pkey PRIMARY KEY (name);


--
-- Name: tool_calls tool_calls_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tool_calls
    ADD CONSTRAINT tool_calls_pkey PRIMARY KEY (id);


--
-- Name: tool_config tool_config_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tool_config
    ADD CONSTRAINT tool_config_pkey PRIMARY KEY (key);


--
-- Name: briefing_turns uq_briefing_turns_session_seq; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.briefing_turns
    ADD CONSTRAINT uq_briefing_turns_session_seq UNIQUE (session_id, seq);


--
-- Name: chapter_builds uq_chapter_builds_chapter_phase; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chapter_builds
    ADD CONSTRAINT uq_chapter_builds_chapter_phase UNIQUE (chapter_id, phase_id);


--
-- Name: chapter_claims uq_chapter_claims_pair; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chapter_claims
    ADD CONSTRAINT uq_chapter_claims_pair UNIQUE (chapter_id, claim_id);


--
-- Name: chapters uq_chapters_id_quest; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chapters
    ADD CONSTRAINT uq_chapters_id_quest UNIQUE (id, quest_id);


--
-- Name: chapters uq_chapters_id_user; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chapters
    ADD CONSTRAINT uq_chapters_id_user UNIQUE (id, user_id);


--
-- Name: chapters uq_chapters_quest_position; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chapters
    ADD CONSTRAINT uq_chapters_quest_position UNIQUE (quest_id, "position");


--
-- Name: chunk_strategies uq_chunk_strategies_name_version; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chunk_strategies
    ADD CONSTRAINT uq_chunk_strategies_name_version UNIQUE (name, version);


--
-- Name: chunks uq_chunks_id_user; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chunks
    ADD CONSTRAINT uq_chunks_id_user UNIQUE (id, user_id);


--
-- Name: chunks uq_chunks_source_strategy_ordinal; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chunks
    ADD CONSTRAINT uq_chunks_source_strategy_ordinal UNIQUE (source_id, strategy_id, ordinal);


--
-- Name: claim_derivations uq_claim_derivations_positions; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.claim_derivations
    ADD CONSTRAINT uq_claim_derivations_positions UNIQUE (claim_id, "position");


--
-- Name: claims uq_claims_id_quest; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.claims
    ADD CONSTRAINT uq_claims_id_quest UNIQUE (id, quest_id);


--
-- Name: claims uq_claims_id_user; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.claims
    ADD CONSTRAINT uq_claims_id_user UNIQUE (id, user_id);


--
-- Name: claims uq_claims_quest_canonical; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.claims
    ADD CONSTRAINT uq_claims_quest_canonical UNIQUE (quest_id, canonical_text);


--
-- Name: claims uq_claims_quest_seq; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.claims
    ADD CONSTRAINT uq_claims_quest_seq UNIQUE (quest_id, quest_seq);


--
-- Name: claims uq_claims_quest_urn; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.claims
    ADD CONSTRAINT uq_claims_quest_urn UNIQUE (quest_id, urn);


--
-- Name: emb_bge_m3_1024 uq_emb_bge_m3_1024_id_user; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.emb_bge_m3_1024
    ADD CONSTRAINT uq_emb_bge_m3_1024_id_user UNIQUE (id, user_id);


--
-- Name: emb_bge_m3_1024 uq_emb_bge_m3_1024_target; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.emb_bge_m3_1024
    ADD CONSTRAINT uq_emb_bge_m3_1024_target UNIQUE NULLS NOT DISTINCT (target_kind, chunk_id, claim_id, need_id, chapter_id);


--
-- Name: emb_minilm_ab_384 uq_emb_minilm_ab_384_id_user; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.emb_minilm_ab_384
    ADD CONSTRAINT uq_emb_minilm_ab_384_id_user UNIQUE (id, user_id);


--
-- Name: emb_minilm_ab_384 uq_emb_minilm_ab_384_target; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.emb_minilm_ab_384
    ADD CONSTRAINT uq_emb_minilm_ab_384_target UNIQUE NULLS NOT DISTINCT (target_kind, chunk_id, claim_id, need_id);


--
-- Name: embed_jobs uq_embed_jobs_id_quest; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.embed_jobs
    ADD CONSTRAINT uq_embed_jobs_id_quest UNIQUE (id, quest_id);


--
-- Name: embed_jobs uq_embed_jobs_id_user; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.embed_jobs
    ADD CONSTRAINT uq_embed_jobs_id_user UNIQUE (id, user_id);


--
-- Name: embedding_models uq_embedding_models_id_status; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.embedding_models
    ADD CONSTRAINT uq_embedding_models_id_status UNIQUE (id, status);


--
-- Name: embedding_models uq_embedding_models_provider_wire; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.embedding_models
    ADD CONSTRAINT uq_embedding_models_provider_wire UNIQUE (provider, wire_name);


--
-- Name: embedding_models uq_embedding_models_slug; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.embedding_models
    ADD CONSTRAINT uq_embedding_models_slug UNIQUE (slug);


--
-- Name: embedding_models uq_embedding_models_table_name; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.embedding_models
    ADD CONSTRAINT uq_embedding_models_table_name UNIQUE (table_name);


--
-- Name: evidence_edges uq_evidence_edges_positions; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.evidence_edges
    ADD CONSTRAINT uq_evidence_edges_positions UNIQUE (evidence_id, relation, "position");


--
-- Name: evidence uq_evidence_id_quest; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.evidence
    ADD CONSTRAINT uq_evidence_id_quest UNIQUE (id, quest_id);


--
-- Name: evidence uq_evidence_quest_range; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.evidence
    ADD CONSTRAINT uq_evidence_quest_range UNIQUE (quest_id, source_id, byte_start, byte_end);


--
-- Name: frontier_entries uq_frontier_id_quest; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.frontier_entries
    ADD CONSTRAINT uq_frontier_id_quest UNIQUE (id, quest_id);


--
-- Name: frontier_entries uq_frontier_id_user; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.frontier_entries
    ADD CONSTRAINT uq_frontier_id_user UNIQUE (id, user_id);


--
-- Name: frontier_entries uq_frontier_need; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.frontier_entries
    ADD CONSTRAINT uq_frontier_need UNIQUE (quest_id, need);


--
-- Name: llm_providers uq_llm_providers_name; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.llm_providers
    ADD CONSTRAINT uq_llm_providers_name UNIQUE (name);


--
-- Name: phase_transitions uq_phase_transitions_ordinal; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.phase_transitions
    ADD CONSTRAINT uq_phase_transitions_ordinal UNIQUE (ordinal);


--
-- Name: phases uq_phases_id_quest; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.phases
    ADD CONSTRAINT uq_phases_id_quest UNIQUE (id, quest_id);


--
-- Name: phases uq_phases_id_quest_kind; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.phases
    ADD CONSTRAINT uq_phases_id_quest_kind UNIQUE (id, quest_id, kind);


--
-- Name: phases uq_phases_id_quest_kind_state; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.phases
    ADD CONSTRAINT uq_phases_id_quest_kind_state UNIQUE (id, quest_id, kind, state);


--
-- Name: phases uq_phases_quest_kind_round_attempt; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.phases
    ADD CONSTRAINT uq_phases_quest_kind_round_attempt UNIQUE (quest_id, kind, round_no, attempt_no);


--
-- Name: quests uq_quests_id_user; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.quests
    ADD CONSTRAINT uq_quests_id_user UNIQUE (id, user_id);


--
-- Name: report_baselines uq_report_baselines_quest; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.report_baselines
    ADD CONSTRAINT uq_report_baselines_quest UNIQUE (quest_id);


--
-- Name: report_citations uq_report_citations_id_version; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.report_citations
    ADD CONSTRAINT uq_report_citations_id_version UNIQUE (id, report_version_id);


--
-- Name: report_citations uq_report_citations_ordinal; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.report_citations
    ADD CONSTRAINT uq_report_citations_ordinal UNIQUE (report_version_id, ordinal);


--
-- Name: report_versions uq_report_versions_id_quest; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.report_versions
    ADD CONSTRAINT uq_report_versions_id_quest UNIQUE (id, quest_id);


--
-- Name: report_versions uq_report_versions_quest_seq; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.report_versions
    ADD CONSTRAINT uq_report_versions_quest_seq UNIQUE (quest_id, version_seq);


--
-- Name: search_results uq_search_results_quest_result; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.search_results
    ADD CONSTRAINT uq_search_results_quest_result UNIQUE (quest_id, result_seq);


--
-- Name: search_results uq_search_results_quest_search_ord; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.search_results
    ADD CONSTRAINT uq_search_results_quest_search_ord UNIQUE (quest_id, search_seq, ord);


--
-- Name: section_drafts uq_section_drafts_id_quest; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.section_drafts
    ADD CONSTRAINT uq_section_drafts_id_quest UNIQUE (id, quest_id);


--
-- Name: section_drafts uq_section_drafts_quest_chapter; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.section_drafts
    ADD CONSTRAINT uq_section_drafts_quest_chapter UNIQUE (quest_id, section_chapter_id);


--
-- Name: section_drafts uq_section_drafts_quest_question; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.section_drafts
    ADD CONSTRAINT uq_section_drafts_quest_question UNIQUE (quest_id, section_question_id);


--
-- Name: section_drafts uq_section_drafts_quest_stage; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.section_drafts
    ADD CONSTRAINT uq_section_drafts_quest_stage UNIQUE (quest_id, stage_key);


--
-- Name: serve_receipts uq_serve_receipts_id_quest; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.serve_receipts
    ADD CONSTRAINT uq_serve_receipts_id_quest UNIQUE (id, quest_id);


--
-- Name: serve_receipts uq_serve_receipts_id_user; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.serve_receipts
    ADD CONSTRAINT uq_serve_receipts_id_user UNIQUE (id, user_id);


--
-- Name: sessions uq_sessions_id_phase; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sessions
    ADD CONSTRAINT uq_sessions_id_phase UNIQUE (id, phase_id);


--
-- Name: sessions uq_sessions_id_quest; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sessions
    ADD CONSTRAINT uq_sessions_id_quest UNIQUE (id, quest_id);


--
-- Name: sources uq_sources_id_user; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sources
    ADD CONSTRAINT uq_sources_id_user UNIQUE (id, user_id);


--
-- Name: sources uq_sources_id_user_bytes; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sources
    ADD CONSTRAINT uq_sources_id_user_bytes UNIQUE (id, user_id, snapshot_byte_count);


--
-- Name: sources uq_sources_user_urn; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sources
    ADD CONSTRAINT uq_sources_user_urn UNIQUE (user_id, urn);


--
-- Name: stop_rules uq_stop_rules_config_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stop_rules
    ADD CONSTRAINT uq_stop_rules_config_key UNIQUE (config_key);


--
-- Name: stop_rules uq_stop_rules_rule_id; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stop_rules
    ADD CONSTRAINT uq_stop_rules_rule_id UNIQUE (rule_id);


--
-- Name: tool_calls uq_tool_calls_session_seq; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tool_calls
    ADD CONSTRAINT uq_tool_calls_session_seq UNIQUE (session_id, seq);


--
-- Name: usage_events uq_usage_events_id_user; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usage_events
    ADD CONSTRAINT uq_usage_events_id_user UNIQUE (id, user_id);


--
-- Name: users uq_users_handle; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT uq_users_handle UNIQUE (handle);


--
-- Name: web_providers uq_web_providers_name; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.web_providers
    ADD CONSTRAINT uq_web_providers_name UNIQUE (name);


--
-- Name: workspaces uq_workspaces_name; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.workspaces
    ADD CONSTRAINT uq_workspaces_name UNIQUE (name);


--
-- Name: usage_events usage_events_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usage_events
    ADD CONSTRAINT usage_events_pkey PRIMARY KEY (id);


--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (id);


--
-- Name: web_providers web_providers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.web_providers
    ADD CONSTRAINT web_providers_pkey PRIMARY KEY (id);


--
-- Name: workspaces workspaces_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.workspaces
    ADD CONSTRAINT workspaces_pkey PRIMARY KEY (id);


--
-- Name: idx_briefing_turns_session_state; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_briefing_turns_session_state ON public.briefing_turns USING btree (session_id, state, seq);


--
-- Name: idx_cap_records_user_surface; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_cap_records_user_surface ON public.cap_records USING btree (user_id, surface, occurred_at);


--
-- Name: idx_chunks_search_tsv; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_chunks_search_tsv ON public.chunks USING gin (search_tsv);


--
-- Name: idx_chunks_strategy; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_chunks_strategy ON public.chunks USING btree (strategy_id);


--
-- Name: idx_claim_derivations_parent; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_claim_derivations_parent ON public.claim_derivations USING btree (parent_claim_id);


--
-- Name: idx_claims_built_for_chapter; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_claims_built_for_chapter ON public.claims USING btree (built_for_chapter_id) WHERE (built_for_chapter_id IS NOT NULL);


--
-- Name: idx_claims_origin; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_claims_origin ON public.claims USING btree (origin_quest_id);


--
-- Name: idx_emb_bge_m3_1024_hnsw; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_emb_bge_m3_1024_hnsw ON public.emb_bge_m3_1024 USING hnsw (embedding public.vector_cosine_ops);


--
-- Name: idx_emb_bge_m3_1024_job; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_emb_bge_m3_1024_job ON public.emb_bge_m3_1024 USING btree (job_id);


--
-- Name: idx_emb_bge_m3_1024_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_emb_bge_m3_1024_user ON public.emb_bge_m3_1024 USING btree (user_id);


--
-- Name: idx_emb_minilm_ab_384_hnsw; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_emb_minilm_ab_384_hnsw ON public.emb_minilm_ab_384 USING hnsw (embedding public.vector_cosine_ops);


--
-- Name: idx_emb_minilm_ab_384_job; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_emb_minilm_ab_384_job ON public.emb_minilm_ab_384 USING btree (job_id);


--
-- Name: idx_emb_minilm_ab_384_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_emb_minilm_ab_384_user ON public.emb_minilm_ab_384 USING btree (user_id);


--
-- Name: idx_embed_jobs_state; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_embed_jobs_state ON public.embed_jobs USING btree (state) WHERE (state = ANY (ARRAY['pending'::text, 'running'::text]));


--
-- Name: idx_embed_jobs_user_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_embed_jobs_user_created ON public.embed_jobs USING btree (user_id, created_at DESC);


--
-- Name: idx_evidence_edges_claim; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_evidence_edges_claim ON public.evidence_edges USING btree (claim_id, relation);


--
-- Name: idx_evidence_quest; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_evidence_quest ON public.evidence USING btree (quest_id);


--
-- Name: idx_evidence_source; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_evidence_source ON public.evidence USING btree (source_id);


--
-- Name: idx_frontier_claim; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_frontier_claim ON public.frontier_entries USING btree (claim_id);


--
-- Name: idx_frontier_open_order; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_frontier_open_order ON public.frontier_entries USING btree (quest_id, ((uncertainty * relevance)) DESC, claim_id) WHERE (state = 'open'::text);


--
-- Name: idx_qle_quest; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_qle_quest ON public.quest_lifecycle_events USING btree (quest_id, occurred_at);


--
-- Name: idx_quest_sources_source; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_quest_sources_source ON public.quest_sources USING btree (source_id);


--
-- Name: idx_quests_user_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_quests_user_created ON public.quests USING btree (user_id, created_at DESC);


--
-- Name: idx_report_citations_source; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_report_citations_source ON public.report_citations USING btree (source_id);


--
-- Name: idx_report_versions_quest; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_report_versions_quest ON public.report_versions USING btree (quest_id, version_seq);


--
-- Name: idx_resource_grants_grantee_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_resource_grants_grantee_user ON public.resource_grants USING btree (grantee_user_id);


--
-- Name: idx_resource_grants_grantee_workspace; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_resource_grants_grantee_workspace ON public.resource_grants USING btree (grantee_workspace_id);


--
-- Name: idx_search_results_quest_canonical_url; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_search_results_quest_canonical_url ON public.search_results USING btree (quest_id, canonical_url);


--
-- Name: idx_section_defects_draft_open; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_section_defects_draft_open ON public.section_defects USING btree (section_draft_id) WHERE (resolved_at IS NULL);


--
-- Name: idx_serve_receipts_containment; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_serve_receipts_containment ON public.serve_receipts USING btree (quest_id, source_id, byte_start, byte_end);


--
-- Name: idx_serve_receipts_session; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_serve_receipts_session ON public.serve_receipts USING btree (session_id);


--
-- Name: idx_sessions_quest_started; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_sessions_quest_started ON public.sessions USING btree (quest_id, started_at DESC);


--
-- Name: idx_sources_user_fetched; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_sources_user_fetched ON public.sources USING btree (user_id, fetched_at DESC);


--
-- Name: idx_tool_calls_quest; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tool_calls_quest ON public.tool_calls USING btree (quest_id, created_at DESC);


--
-- Name: idx_tool_calls_session; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tool_calls_session ON public.tool_calls USING btree (session_id);


--
-- Name: idx_usage_quest; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_usage_quest ON public.usage_events USING btree (quest_id, created_at DESC);


--
-- Name: idx_usage_session; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_usage_session ON public.usage_events USING btree (session_id);


--
-- Name: idx_usage_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_usage_user ON public.usage_events USING btree (user_id, created_at DESC);


--
-- Name: idx_workspace_members_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_workspace_members_user ON public.workspace_members USING btree (user_id);


--
-- Name: index_users_on_github_uid; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_users_on_github_uid ON public.users USING btree (github_uid);


--
-- Name: uq_embed_jobs_idem_active; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_embed_jobs_idem_active ON public.embed_jobs USING btree (idem_key) WHERE (state <> 'failed'::text);


--
-- Name: uq_frontier_open_per_claim; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_frontier_open_per_claim ON public.frontier_entries USING btree (quest_id, claim_id) WHERE (state = 'open'::text);


--
-- Name: uq_ladder_passes_rung; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_ladder_passes_rung ON public.ladder_passes USING btree (model, rung, serving_stack, passed_at);


--
-- Name: uq_quest_lifecycle_archive_once; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_quest_lifecycle_archive_once ON public.quest_lifecycle_events USING btree (quest_id) WHERE (to_state = 'archived'::text);


--
-- Name: uq_quests_handle_lower; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_quests_handle_lower ON public.quests USING btree (lower(handle));


--
-- Name: uq_report_baselines_id_lower; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_report_baselines_id_lower ON public.report_baselines USING btree (lower(id));


--
-- Name: uq_report_versions_id_lower; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_report_versions_id_lower ON public.report_versions USING btree (lower(id));


--
-- Name: uq_report_versions_one_standing; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_report_versions_one_standing ON public.report_versions USING btree (quest_id) WHERE standing;


--
-- Name: briefing_turns briefing_turns_quest_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.briefing_turns
    ADD CONSTRAINT briefing_turns_quest_id_fkey FOREIGN KEY (quest_id) REFERENCES public.quests(id) ON DELETE CASCADE;


--
-- Name: briefing_turns briefing_turns_session_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.briefing_turns
    ADD CONSTRAINT briefing_turns_session_id_fkey FOREIGN KEY (session_id) REFERENCES public.sessions(id) ON DELETE CASCADE;


--
-- Name: briefing_turns briefing_turns_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.briefing_turns
    ADD CONSTRAINT briefing_turns_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: cap_records cap_records_quest_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cap_records
    ADD CONSTRAINT cap_records_quest_id_fkey FOREIGN KEY (quest_id) REFERENCES public.quests(id) ON DELETE CASCADE;


--
-- Name: cap_records cap_records_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cap_records
    ADD CONSTRAINT cap_records_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: chapter_builds fk_chapter_builds_chapter; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chapter_builds
    ADD CONSTRAINT fk_chapter_builds_chapter FOREIGN KEY (chapter_id, quest_id) REFERENCES public.chapters(id, quest_id);


--
-- Name: chapter_builds fk_chapter_builds_phase; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chapter_builds
    ADD CONSTRAINT fk_chapter_builds_phase FOREIGN KEY (phase_id, quest_id) REFERENCES public.phases(id, quest_id);


--
-- Name: chapter_builds fk_chapter_builds_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chapter_builds
    ADD CONSTRAINT fk_chapter_builds_quest FOREIGN KEY (quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: chapter_claims fk_chapter_claims_chapter; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chapter_claims
    ADD CONSTRAINT fk_chapter_claims_chapter FOREIGN KEY (chapter_id, quest_id) REFERENCES public.chapters(id, quest_id);


--
-- Name: chapter_claims fk_chapter_claims_claim; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chapter_claims
    ADD CONSTRAINT fk_chapter_claims_claim FOREIGN KEY (claim_id, quest_id) REFERENCES public.claims(id, quest_id);


--
-- Name: chapter_claims fk_chapter_claims_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chapter_claims
    ADD CONSTRAINT fk_chapter_claims_quest FOREIGN KEY (quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: chapters fk_chapters_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chapters
    ADD CONSTRAINT fk_chapters_quest FOREIGN KEY (quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: chunks fk_chunks_source; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chunks
    ADD CONSTRAINT fk_chunks_source FOREIGN KEY (source_id, user_id, snapshot_byte_count) REFERENCES public.sources(id, user_id, snapshot_byte_count);


--
-- Name: chunks fk_chunks_strategy; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chunks
    ADD CONSTRAINT fk_chunks_strategy FOREIGN KEY (strategy_id) REFERENCES public.chunk_strategies(id);


--
-- Name: claim_derivations fk_claim_derivations_claim; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.claim_derivations
    ADD CONSTRAINT fk_claim_derivations_claim FOREIGN KEY (claim_id, quest_id) REFERENCES public.claims(id, quest_id);


--
-- Name: claim_derivations fk_claim_derivations_parent; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.claim_derivations
    ADD CONSTRAINT fk_claim_derivations_parent FOREIGN KEY (parent_claim_id, quest_id) REFERENCES public.claims(id, quest_id);


--
-- Name: claim_derivations fk_claim_derivations_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.claim_derivations
    ADD CONSTRAINT fk_claim_derivations_quest FOREIGN KEY (quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: claims fk_claims_built_for_chapter; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.claims
    ADD CONSTRAINT fk_claims_built_for_chapter FOREIGN KEY (built_for_chapter_id, quest_id) REFERENCES public.chapters(id, quest_id);


--
-- Name: claims fk_claims_created_session; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.claims
    ADD CONSTRAINT fk_claims_created_session FOREIGN KEY (created_session_id, quest_id) REFERENCES public.sessions(id, quest_id);


--
-- Name: claims fk_claims_origin_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.claims
    ADD CONSTRAINT fk_claims_origin_quest FOREIGN KEY (origin_quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: claims fk_claims_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.claims
    ADD CONSTRAINT fk_claims_quest FOREIGN KEY (quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: conflict_sources fk_conflict_sources_conflict; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conflict_sources
    ADD CONSTRAINT fk_conflict_sources_conflict FOREIGN KEY (conflict_id) REFERENCES public.conflicts(id) ON DELETE CASCADE;


--
-- Name: conflict_sources fk_conflict_sources_source; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conflict_sources
    ADD CONSTRAINT fk_conflict_sources_source FOREIGN KEY (source_id, user_id) REFERENCES public.sources(id, user_id);


--
-- Name: conflicts fk_conflicts_claim; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conflicts
    ADD CONSTRAINT fk_conflicts_claim FOREIGN KEY (claim_id, quest_id) REFERENCES public.claims(id, quest_id);


--
-- Name: conflicts fk_conflicts_created_session; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conflicts
    ADD CONSTRAINT fk_conflicts_created_session FOREIGN KEY (created_session_id, quest_id) REFERENCES public.sessions(id, quest_id);


--
-- Name: conflicts fk_conflicts_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conflicts
    ADD CONSTRAINT fk_conflicts_quest FOREIGN KEY (quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: emb_bge_m3_1024 fk_emb_bge_m3_1024_chapter; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.emb_bge_m3_1024
    ADD CONSTRAINT fk_emb_bge_m3_1024_chapter FOREIGN KEY (chapter_id, user_id) REFERENCES public.chapters(id, user_id);


--
-- Name: emb_bge_m3_1024 fk_emb_bge_m3_1024_chunk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.emb_bge_m3_1024
    ADD CONSTRAINT fk_emb_bge_m3_1024_chunk FOREIGN KEY (chunk_id, user_id) REFERENCES public.chunks(id, user_id);


--
-- Name: emb_bge_m3_1024 fk_emb_bge_m3_1024_claim; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.emb_bge_m3_1024
    ADD CONSTRAINT fk_emb_bge_m3_1024_claim FOREIGN KEY (claim_id, user_id) REFERENCES public.claims(id, user_id);


--
-- Name: emb_bge_m3_1024 fk_emb_bge_m3_1024_job; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.emb_bge_m3_1024
    ADD CONSTRAINT fk_emb_bge_m3_1024_job FOREIGN KEY (job_id, user_id) REFERENCES public.embed_jobs(id, user_id);


--
-- Name: emb_bge_m3_1024 fk_emb_bge_m3_1024_model; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.emb_bge_m3_1024
    ADD CONSTRAINT fk_emb_bge_m3_1024_model FOREIGN KEY (model_id, model_status) REFERENCES public.embedding_models(id, status);


--
-- Name: emb_bge_m3_1024 fk_emb_bge_m3_1024_need; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.emb_bge_m3_1024
    ADD CONSTRAINT fk_emb_bge_m3_1024_need FOREIGN KEY (need_id, user_id) REFERENCES public.frontier_entries(id, user_id);


--
-- Name: emb_minilm_ab_384 fk_emb_minilm_ab_384_chunk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.emb_minilm_ab_384
    ADD CONSTRAINT fk_emb_minilm_ab_384_chunk FOREIGN KEY (chunk_id, user_id) REFERENCES public.chunks(id, user_id);


--
-- Name: emb_minilm_ab_384 fk_emb_minilm_ab_384_claim; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.emb_minilm_ab_384
    ADD CONSTRAINT fk_emb_minilm_ab_384_claim FOREIGN KEY (claim_id, user_id) REFERENCES public.claims(id, user_id);


--
-- Name: emb_minilm_ab_384 fk_emb_minilm_ab_384_job; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.emb_minilm_ab_384
    ADD CONSTRAINT fk_emb_minilm_ab_384_job FOREIGN KEY (job_id, user_id) REFERENCES public.embed_jobs(id, user_id);


--
-- Name: emb_minilm_ab_384 fk_emb_minilm_ab_384_model; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.emb_minilm_ab_384
    ADD CONSTRAINT fk_emb_minilm_ab_384_model FOREIGN KEY (model_id, model_status) REFERENCES public.embedding_models(id, status);


--
-- Name: emb_minilm_ab_384 fk_emb_minilm_ab_384_need; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.emb_minilm_ab_384
    ADD CONSTRAINT fk_emb_minilm_ab_384_need FOREIGN KEY (need_id, user_id) REFERENCES public.frontier_entries(id, user_id);


--
-- Name: embed_jobs fk_embed_jobs_model; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.embed_jobs
    ADD CONSTRAINT fk_embed_jobs_model FOREIGN KEY (model_id) REFERENCES public.embedding_models(id);


--
-- Name: embed_jobs fk_embed_jobs_phase; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.embed_jobs
    ADD CONSTRAINT fk_embed_jobs_phase FOREIGN KEY (phase_id, quest_id) REFERENCES public.phases(id, quest_id);


--
-- Name: embed_jobs fk_embed_jobs_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.embed_jobs
    ADD CONSTRAINT fk_embed_jobs_quest FOREIGN KEY (quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: embed_jobs fk_embed_jobs_source; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.embed_jobs
    ADD CONSTRAINT fk_embed_jobs_source FOREIGN KEY (source_id, user_id) REFERENCES public.sources(id, user_id);


--
-- Name: embed_jobs fk_embed_jobs_strategy; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.embed_jobs
    ADD CONSTRAINT fk_embed_jobs_strategy FOREIGN KEY (strategy_id) REFERENCES public.chunk_strategies(id);


--
-- Name: embed_jobs fk_embed_jobs_usage; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.embed_jobs
    ADD CONSTRAINT fk_embed_jobs_usage FOREIGN KEY (usage_event_id, user_id) REFERENCES public.usage_events(id, user_id);


--
-- Name: embed_jobs fk_embed_jobs_user; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.embed_jobs
    ADD CONSTRAINT fk_embed_jobs_user FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: evidence fk_evidence_created_session; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.evidence
    ADD CONSTRAINT fk_evidence_created_session FOREIGN KEY (created_session_id, quest_id) REFERENCES public.sessions(id, quest_id);


--
-- Name: evidence_edges fk_evidence_edges_claim; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.evidence_edges
    ADD CONSTRAINT fk_evidence_edges_claim FOREIGN KEY (claim_id, quest_id) REFERENCES public.claims(id, quest_id);


--
-- Name: evidence_edges fk_evidence_edges_evidence; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.evidence_edges
    ADD CONSTRAINT fk_evidence_edges_evidence FOREIGN KEY (evidence_id, quest_id) REFERENCES public.evidence(id, quest_id);


--
-- Name: evidence_edges fk_evidence_edges_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.evidence_edges
    ADD CONSTRAINT fk_evidence_edges_quest FOREIGN KEY (quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: evidence fk_evidence_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.evidence
    ADD CONSTRAINT fk_evidence_quest FOREIGN KEY (quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: evidence fk_evidence_source; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.evidence
    ADD CONSTRAINT fk_evidence_source FOREIGN KEY (source_id, user_id, snapshot_byte_count) REFERENCES public.sources(id, user_id, snapshot_byte_count);


--
-- Name: frontier_entries fk_frontier_claim; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.frontier_entries
    ADD CONSTRAINT fk_frontier_claim FOREIGN KEY (claim_id, quest_id) REFERENCES public.claims(id, quest_id);


--
-- Name: frontier_entries fk_frontier_entries_chapter; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.frontier_entries
    ADD CONSTRAINT fk_frontier_entries_chapter FOREIGN KEY (chapter_id, quest_id) REFERENCES public.chapters(id, quest_id);


--
-- Name: frontier_entries fk_frontier_parent; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.frontier_entries
    ADD CONSTRAINT fk_frontier_parent FOREIGN KEY (parent_id, quest_id) REFERENCES public.frontier_entries(id, quest_id);


--
-- Name: frontier_entries fk_frontier_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.frontier_entries
    ADD CONSTRAINT fk_frontier_quest FOREIGN KEY (quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: frontier_entries fk_frontier_spawned_phase; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.frontier_entries
    ADD CONSTRAINT fk_frontier_spawned_phase FOREIGN KEY (spawned_by_phase_id, quest_id) REFERENCES public.phases(id, quest_id);


--
-- Name: phases fk_phases_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.phases
    ADD CONSTRAINT fk_phases_quest FOREIGN KEY (quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: quest_lifecycle_events fk_qle_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.quest_lifecycle_events
    ADD CONSTRAINT fk_qle_quest FOREIGN KEY (quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: quest_lifecycle_events fk_quest_lifecycle_verification; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.quest_lifecycle_events
    ADD CONSTRAINT fk_quest_lifecycle_verification FOREIGN KEY (verification_phase_id, quest_id, verification_phase_kind, verification_phase_state) REFERENCES public.phases(id, quest_id, kind, state);


--
-- Name: quest_sources fk_quest_sources_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.quest_sources
    ADD CONSTRAINT fk_quest_sources_quest FOREIGN KEY (quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: quest_sources fk_quest_sources_source; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.quest_sources
    ADD CONSTRAINT fk_quest_sources_source FOREIGN KEY (source_id, user_id) REFERENCES public.sources(id, user_id);


--
-- Name: quests fk_quests_source_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.quests
    ADD CONSTRAINT fk_quests_source_quest FOREIGN KEY (source_quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: quests fk_quests_user; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.quests
    ADD CONSTRAINT fk_quests_user FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: report_baselines fk_report_baselines_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.report_baselines
    ADD CONSTRAINT fk_report_baselines_quest FOREIGN KEY (quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: report_baselines fk_report_baselines_session; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.report_baselines
    ADD CONSTRAINT fk_report_baselines_session FOREIGN KEY (created_session_id) REFERENCES public.sessions(id);


--
-- Name: report_citations fk_report_citations_import_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.report_citations
    ADD CONSTRAINT fk_report_citations_import_quest FOREIGN KEY (import_source_quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: report_citations fk_report_citations_imported_source; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.report_citations
    ADD CONSTRAINT fk_report_citations_imported_source FOREIGN KEY (imported_source_id) REFERENCES public.sources(id);


--
-- Name: report_citations fk_report_citations_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.report_citations
    ADD CONSTRAINT fk_report_citations_quest FOREIGN KEY (quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: report_citations fk_report_citations_report; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.report_citations
    ADD CONSTRAINT fk_report_citations_report FOREIGN KEY (report_version_id, quest_id) REFERENCES public.report_versions(id, quest_id);


--
-- Name: report_citations fk_report_citations_source; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.report_citations
    ADD CONSTRAINT fk_report_citations_source FOREIGN KEY (source_id, user_id) REFERENCES public.sources(id, user_id);


--
-- Name: report_versions fk_report_versions_phase; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.report_versions
    ADD CONSTRAINT fk_report_versions_phase FOREIGN KEY (synthesis_phase_id, quest_id, synthesis_phase_kind) REFERENCES public.phases(id, quest_id, kind);


--
-- Name: report_versions fk_report_versions_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.report_versions
    ADD CONSTRAINT fk_report_versions_quest FOREIGN KEY (quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: report_versions fk_report_versions_session; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.report_versions
    ADD CONSTRAINT fk_report_versions_session FOREIGN KEY (created_session_id, synthesis_phase_id) REFERENCES public.sessions(id, phase_id);


--
-- Name: resource_grants fk_resource_grants_grantee_user; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.resource_grants
    ADD CONSTRAINT fk_resource_grants_grantee_user FOREIGN KEY (grantee_user_id) REFERENCES public.users(id);


--
-- Name: resource_grants fk_resource_grants_grantee_workspace; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.resource_grants
    ADD CONSTRAINT fk_resource_grants_grantee_workspace FOREIGN KEY (grantee_workspace_id) REFERENCES public.workspaces(id);


--
-- Name: resource_grants fk_resource_grants_owner; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.resource_grants
    ADD CONSTRAINT fk_resource_grants_owner FOREIGN KEY (owner_user_id) REFERENCES public.users(id);


--
-- Name: resource_grants fk_resource_grants_source; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.resource_grants
    ADD CONSTRAINT fk_resource_grants_source FOREIGN KEY (source_id, owner_user_id) REFERENCES public.sources(id, user_id);


--
-- Name: section_defects fk_section_defects_draft; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.section_defects
    ADD CONSTRAINT fk_section_defects_draft FOREIGN KEY (section_draft_id, quest_id) REFERENCES public.section_drafts(id, quest_id) ON DELETE CASCADE;


--
-- Name: section_defects fk_section_defects_phase; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.section_defects
    ADD CONSTRAINT fk_section_defects_phase FOREIGN KEY (raised_by_phase_id, quest_id) REFERENCES public.phases(id, quest_id) ON DELETE CASCADE;


--
-- Name: section_defects fk_section_defects_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.section_defects
    ADD CONSTRAINT fk_section_defects_quest FOREIGN KEY (quest_id, user_id) REFERENCES public.quests(id, user_id) ON DELETE CASCADE;


--
-- Name: section_drafts fk_section_drafts_bound_version; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.section_drafts
    ADD CONSTRAINT fk_section_drafts_bound_version FOREIGN KEY (bound_version_id, quest_id) REFERENCES public.report_versions(id, quest_id);


--
-- Name: section_drafts fk_section_drafts_chapter; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.section_drafts
    ADD CONSTRAINT fk_section_drafts_chapter FOREIGN KEY (section_chapter_id, quest_id) REFERENCES public.chapters(id, quest_id) ON DELETE CASCADE;


--
-- Name: section_drafts fk_section_drafts_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.section_drafts
    ADD CONSTRAINT fk_section_drafts_quest FOREIGN KEY (quest_id, user_id) REFERENCES public.quests(id, user_id) ON DELETE CASCADE;


--
-- Name: section_drafts fk_section_drafts_question; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.section_drafts
    ADD CONSTRAINT fk_section_drafts_question FOREIGN KEY (section_question_id, quest_id) REFERENCES public.frontier_entries(id, quest_id) ON DELETE CASCADE;


--
-- Name: section_drafts fk_section_drafts_session; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.section_drafts
    ADD CONSTRAINT fk_section_drafts_session FOREIGN KEY (created_session_id, quest_id) REFERENCES public.sessions(id, quest_id);


--
-- Name: serve_receipts fk_serve_receipts_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.serve_receipts
    ADD CONSTRAINT fk_serve_receipts_quest FOREIGN KEY (quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: serve_receipts fk_serve_receipts_session; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.serve_receipts
    ADD CONSTRAINT fk_serve_receipts_session FOREIGN KEY (session_id, quest_id) REFERENCES public.sessions(id, quest_id);


--
-- Name: serve_receipts fk_serve_receipts_source; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.serve_receipts
    ADD CONSTRAINT fk_serve_receipts_source FOREIGN KEY (source_id, user_id) REFERENCES public.sources(id, user_id);


--
-- Name: sessions fk_sessions_phase; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sessions
    ADD CONSTRAINT fk_sessions_phase FOREIGN KEY (phase_id, quest_id) REFERENCES public.phases(id, quest_id);


--
-- Name: sessions fk_sessions_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sessions
    ADD CONSTRAINT fk_sessions_quest FOREIGN KEY (quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: sources fk_sources_independence_of; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sources
    ADD CONSTRAINT fk_sources_independence_of FOREIGN KEY (independence_of, user_id) REFERENCES public.sources(id, user_id);


--
-- Name: sources fk_sources_user; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sources
    ADD CONSTRAINT fk_sources_user FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: tool_calls fk_tool_calls_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tool_calls
    ADD CONSTRAINT fk_tool_calls_quest FOREIGN KEY (quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: tool_calls fk_tool_calls_session; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tool_calls
    ADD CONSTRAINT fk_tool_calls_session FOREIGN KEY (session_id, quest_id) REFERENCES public.sessions(id, quest_id);


--
-- Name: usage_events fk_usage_phase; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usage_events
    ADD CONSTRAINT fk_usage_phase FOREIGN KEY (phase_id, quest_id) REFERENCES public.phases(id, quest_id);


--
-- Name: usage_events fk_usage_quest; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usage_events
    ADD CONSTRAINT fk_usage_quest FOREIGN KEY (quest_id, user_id) REFERENCES public.quests(id, user_id);


--
-- Name: usage_events fk_usage_session; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usage_events
    ADD CONSTRAINT fk_usage_session FOREIGN KEY (session_id, phase_id) REFERENCES public.sessions(id, phase_id);


--
-- Name: usage_events fk_usage_user; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usage_events
    ADD CONSTRAINT fk_usage_user FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: workspace_members fk_workspace_members_user; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.workspace_members
    ADD CONSTRAINT fk_workspace_members_user FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: workspace_members fk_workspace_members_workspace; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.workspace_members
    ADD CONSTRAINT fk_workspace_members_workspace FOREIGN KEY (workspace_id) REFERENCES public.workspaces(id);


--
-- Name: workspaces fk_workspaces_creator; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.workspaces
    ADD CONSTRAINT fk_workspaces_creator FOREIGN KEY (created_by_user_id) REFERENCES public.users(id);


--
-- Name: search_results search_results_quest_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.search_results
    ADD CONSTRAINT search_results_quest_id_fkey FOREIGN KEY (quest_id) REFERENCES public.quests(id) ON DELETE CASCADE;


--
-- PostgreSQL database dump complete
--


SET search_path TO "$user", public;

INSERT INTO schema_migrations (filename) VALUES
('20261030000000_create_users.rb'),
('20261030000100_create_documents.rb'),
('20261124000001_drop_substrate_users.rb'),
('20261124000002_create_core_model_i01.rb'),
('20261124000003_add_cross_quest_i02.rb'),
('20261124000004_add_retrieval_i03.rb'),
('20261124000005_add_ladder_passes.rb'),
('20261124000006_add_users_auth_columns.rb'),
('20261124000007_add_quest_process_config_tables.rb'),
('20261124000008_add_engine_config_i04.rb'),
('20261124000009_add_tool_config_i05.rb'),
('20261124000010_add_tripwire_views_i07.rb'),
('20261124000011_add_cap_records.rb'),
('20261125000001_add_briefing_turns.rb'),
('20261128000002_agenda_sources_are_citable.rb'),
('20261128143000_ceiling_tokens_gigatoken.rb'),
('20261129150000_flip_chunks_to_byte_coordinates.rb'),
('20261129151000_add_serve_receipts.rb'),
('20261130120000_flip_evidence_to_byte_citations.rb'),
('20261130150000_add_quests_awaiting_inference_since.rb'),
('20261130190000_add_descent_drain_phase_kind.rb'),
('20261202030000_add_v_path_status_view.rb'),
('20261202040000_add_chapters.rb'),
('20261202050000_add_frontier_chapter_provenance.rb'),
('20261202060000_embed_the_skeleton.rb'),
('20261202070000_add_complete_to_active_lifecycle.rb'),
('20261203080000_add_settle_phase_kind_and_quest_mode.rb'),
('20261203090000_add_corroborate_kind_independence_and_derivation_kind.rb'),
('20261203100000_add_explore_survey_kinds_and_file_note_closures.rb'),
('20261204020000_widen_quests_token_budget_to_bigint.rb'),
('20261204090000_widen_v_unmined_sources_to_every_staged_role.rb'),
('20261205010000_add_build_provenance.rb'),
('20261205140000_add_remediate_phase_kind.rb'),
('20261206090000_add_survey_build_and_explore_build_exits.rb'),
('20261207120000_theta_replaces_mode.rb'),
('20261208090000_question_tree.rb'),
('20261209090000_proposal_unit.rb'),
('20261210090000_session_purpose.rb'),
('20261211090000_uuid_v7_defaults.rb'),
('20261211100000_report_identity_handles.rb'),
('20261212090000_report_baselines.rb'),
('20261213090000_stop_dial_exits.rb'),
('20261213100000_root_filing_stance.rb'),
('20261214090000_closure_note_optional.rb'),
('20261214100000_search_results_ledger.rb'),
('20261215090000_section_drafts.rb'),
('20261216090000_section_defects.rb'),
('20261217090000_ladder_assembly.rb'),
('20261218090000_section_loop.rb');
