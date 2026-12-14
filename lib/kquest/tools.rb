# frozen_string_literal: true

require "fast/completions"
require "zlib"

module Kquest
  # The I05 tool surface (I14): 32 registered tools, of which 31 are callable
  # and the 32nd is the `harness` census name, built on the landed ToolHarness
  # contract. Every tool is a
  # `Fast::Completions::Tool` subclass whose description opens with its
  # canonical call (T-CALL — read from the frozen fixture at runtime); every
  # refusal is `Kquest::Engine::Error` carrying the frozen fixture line with
  # its located slots substituted (DR-01/T-LOCATE) and the census-able
  # rule-id as `error_class`; tenancy comes from the session binding (no
  # tool takes a user parameter — I01 DR-01).
  module Tools
    # The frozen fallback config (the I13 Engine::DEFAULT_CONFIG pattern): DB
    # rows win over these when present, so a mutated seed value heals at the
    # next prepare and a tool constructed against an empty table still
    # carries the design law. The two dedup constants are the CALIBRATED
    # values from the live recalibration run — provenance source:
    # script/dedup_calibration/record.md (I05 DR-07 ruling A / I03 DR-15).
    DEFAULT_CONFIG = {
      "tools.cap_search_rows"          => 20,
      "tools.cap_search_snippet_chars" => 120,
      "tools.cap_list_rows"            => 50,
      "tools.cap_neighbors"            => 50,
      "tools.cap_paths_depth"          => 128,
      "tools.cap_source_list_rows"     => 50,
      "tools.cap_report_section_chars" => 20_000,
      "tools.claim_embedding_model"    => "92000000-0000-4000-8000-000000000001",
      "tools.chunk_embedding_model"    => "92000000-0000-4000-8000-000000000001",
      "tools.dedup_near_top_k"         => 2,
      "tools.dedup_near_floor"         => 0.8387
    }.freeze

    # The ordered 32-name inventory (I05 §2's `tools` block — the census order;
    # the domain split opened the list with the three write names; I05 DR-16
    # added `frontier_list` and I05 DR-17 `chapter_build` beside their families;
    # I50 `proposal-unit` added `propose`/`dispose`/`edit` and deleted
    # `topic_questions`; I05's `subagent_spawn`/`subagent_status` sit with
    # `quest_status`; I64 `section-review` added `section_review` beside the
    # report pair — the arc's one tool). `harness` is a census name, not a
    # callable tool: its three dispatch texts are the landed ToolHarness law
    # (I13); the callable registered surface is the OTHER 31 of the 32 — and
    # I51 `briefing-pen`
    # corrects these three counts to the measured numbers (no behaviour change;
    # `test/tools/registry_test.rb` reads them so a future add breaks the
    # comment rather than the truth).
    INVENTORY = %w[
      claim_add evidence_add claim_set node_get edge_add frontier_add frontier_close
      frontier_file frontier_list
      chapter_build
      status search list paths mass neighbors
      source_read source_grep source_list
      web_search web_fetch
      retrieve
      report_draft report_bind section_review
      propose dispose edit
      harness quest_status subagent_spawn subagent_status
    ].freeze

    # The callable tool classes by name (the 32 rows; Zeitwerk:
    # Kquest::Tools::<Name>). One row per inventory name — so the registered
    # count and the inventory count agree by construction.
    TOOL_CLASSES = {
      "claim_add"       => "ClaimAdd",
      "evidence_add"    => "EvidenceAdd",
      "claim_set"       => "ClaimSet",
      "node_get"        => "NodeGet",
      "edge_add"        => "EdgeAdd",
      "frontier_add"    => "FrontierAdd",
      "frontier_close"  => "FrontierClose",
      "frontier_file"   => "FrontierFile",
      "frontier_list"   => "FrontierList",
      "chapter_build"   => "ChapterBuild",
      "status"          => "Status",
      "search"          => "Search",
      "list"            => "List",
      "paths"           => "Paths",
      "mass"            => "Mass",
      "neighbors"       => "Neighbors",
      "source_read"     => "SourceRead",
      "source_grep"     => "SourceGrep",
      "source_list"     => "SourceList",
      "web_search"      => "WebSearch",
      "web_fetch"       => "WebFetch",
      "agenda_stage"    => "AgendaStage",
      "propose"         => "Propose",
      "dispose"         => "Dispose",
      "edit"            => "Edit",
      "retrieve"        => "Retrieve",
      "report_draft"    => "ReportDraft",
      "report_bind"     => "ReportBind",
      "section_review"  => "SectionReview",
      "quest_status"    => "QuestStatus",
      "subagent_spawn"  => "SubagentSpawn",
      "subagent_status" => "SubagentStatus"
    }.freeze

    # The dispatch aliases (I60 D12; operator ruling (c) — "i like the
    # symmetry"): a name here is rewritten to its canonical target in the
    # harness's `intercept_unknown!` BEFORE any unknown handling, so
    # `claim_get` (the naming asymmetry the finding measured — 29
    # UnofferedToolCall failures: claim_add/claim_set exist, the getter is
    # node_get) resolves through the REAL dispatch. An alias is NEVER a
    # registry row: the census's tool figure cannot move by one (the gate
    # greps the harness arm beside this table). The audit row is written
    # under the canonical tool — the per-tool first-try measurement keeps
    # counting the real tool.
    DISPATCH_ALIASES = { "claim_get" => "node_get" }.freeze

    module_function

    # The tool config lines: {key => value} — the DB's `tool_config` rows
    # over the frozen defaults (the Engine.config pattern).
    def config(conn)
      defaults = DEFAULT_CONFIG.dup
      conn[:tool_config].each do |row|
        defaults[row.fetch(:key)] = row.fetch(:num_value) || row.fetch(:text_value)
      end
      defaults
    end

    # A config value as a plain number (numeric values arrive as BigDecimal).
    # Lines may arrive PLAIN (Tools.config's shape) or as {value:, mode:}
    # hashes (the Engine.config shape the harness carries) — both accepted.
    def config_value(lines, key)
      line = lines.fetch(key)
      value = line.is_a?(Hash) ? line.fetch(:value) : line
      value.is_a?(Numeric) && !value.is_a?(Integer) && value.denominator == 1 ? value.to_i : value
    end

    # The line's mode (advisory|hard) — read ONLY by budget-guard consumers
    # (DR-09); nil for plain-value lines (advisory by default).
    def config_mode(lines, key)
      line = lines[key]
      line.is_a?(Hash) ? line.fetch(:mode, nil) : nil
    end

    # Constructs ONE tool instance bound to the session's tenancy. The
    # session hash carries user_id/quest_id/phase_id (+ id, model, driver) —
    # the same shape ProviderDesk/Ledger consume.
    def build(name, conn:, session:, ledger:, config:, runner: nil)
      klass = TOOL_CLASSES.fetch(name) do
        raise KeyError, "no callable tool named #{name.inspect} " \
                        "(census names are not callable; the legal surface is the registered list)"
      end
      Kquest::Tools.const_get(klass).new(conn: conn, session: session, ledger: ledger,
                                         config: config, runner: runner)
    end

    # The callable list for a surface (the 31; census names filtered — a
    # literal call to the name `harness` lands in the unknown-tool path and
    # is taught the legal list). Instances pre-bound to the tenancy.
    def registry(names, conn:, session:, ledger:, config:, runner: nil)
      names.reject { |n| n == "harness" }.map do |name|
        build(name, conn: conn, session: session, ledger: ledger, config: config, runner: runner)
      end
    end

    # Resolve a subagent profile row into its callable tool list (I05 §8: the
    # profile IS the registration).
    def profile_tools(conn, name)
      row = conn[:subagent_profiles].where(name: name).first
      return nil unless row

      tools = row.fetch(:tools)
      tools.is_a?(String) ? JSON.parse(tools) : tools
    end

    # The base class: config/tenancy injection + the refusal helpers.
    class Base < Fast::Completions::Tool
      def initialize(conn:, session:, ledger:, config:, runner: nil)
        @conn = conn
        @session = session
        @ledger = ledger
        @config = config
        @runner = runner
      end

      attr_reader :conn, :session, :config

      # T-CALL: the registered description OPENS with the canonical call(s)
      # (read from the frozen fixture at runtime — never copied).
      def description = Texts.canonical_description(self.class.tool_name)

      def mutates? = false

      # The three located `takes` strings of the ONE cursor law (BACKLOG
      # H3): the frozen invalid-cursor line lives in ONE fixture copy
      # (fixtures/list.md — search and source_list borrow it through the
      # same composer), and the listing-specific vocabulary is DATA here.
      CURSOR_TAKES = {
        "K" => "K-cursors (K1, K2, … — the claim alias on each line)",
        "E" => "E-cursors (E1, E2, … — the evidence ordinal on each line)",
        "C" => "C-cursors (C1, C2, … — the staging ordinal on each line)",
        "Q" => "Q-cursors (Q1, Q2, … — the question alias on each line; a K-cursor " \
               "still resolves the question whose subject claim is that K)"
      }.freeze

      private

      def user_id = session.fetch(:user_id)
      def quest_id = session.fetch(:quest_id)
      def phase_id = session.fetch(:phase_id)

      def cfg(key)
        return Tools.config_value(config, key) if config.key?(key)

        # engine.* lines live in the Engine config (the harness's own lines);
        # a tool-config-less caller still gets the frozen defaults.
        Kquest::Engine.config_value(Kquest::Engine.config(conn), key)
      end

      def cfg_mode(key)
        return Tools.config_mode(config, key) if config.key?(key)

        Kquest::Engine.config(conn).fetch(key, {}).fetch(:mode, nil)
      end

      # The web-call budget line's MODE source (I16 PHASE-0#2 / I20 Part 5):
      # the quest row's process_config modes under the REGISTRY key
      # `quest.web_call_budget` — the same key + source the phase runner's
      # rule_mode reads (quests.process_config["modes"]); advisory default
      # (DR-09). The mis-keyed `engine.web_call_budget` spelling is dead: no
      # engine_config row ever carried it, so a hardened quest line never
      # reached the tools' pre-wire refusal.
      def quest_budget_mode(quest)
        ((quest.fetch(:process_config) || {})["modes"] || {})["quest.web_call_budget"] || "advisory"
      end

      # The frozen refusal (T-LOCATE/DR-01): the fixture line with its slots
      # substituted, raised as the engine's only error type with the
      # census-able rule-id token as error_class.
      def refuse(tool, class_id, **slots)
        raise Kquest::Engine::Error.new(Texts.refusal(tool, class_id, **slots),
                                        error_class: Texts.error_class(tool, class_id))
      end

      # The §3.9 success notes (pinned constants in Texts — byte-tested
      # against DESIGN.md §3.9 by the loader's tests).
      def bare_note = Texts.bare_note
      def unreferenced_note = Texts.unreferenced_note
      def coercion_note(what) = Texts.coercion_note(what)
      def dedup_note(candidates)
        candidates = candidates.join(", ") if candidates.is_a?(Array)
        Texts.dedup_candidates_note(candidates)
      end
      def cap_note(n:, last_id:) = Texts.cap_note(n: n, last_id: last_id)

      # ── shared tenancy lookups ──────────────────────────────────────────

      # Resolve a node reference: a K-alias ("K24") or a claim urn
      # ("kb:claim:…") within THIS quest. Returns the claims row or nil.
      def find_claim(ref)
        if ref.match(/\AK\d+\z/)
          conn[:claims].where(user_id: user_id, quest_id: quest_id,
                              quest_seq: ref.delete_prefix("K").to_i).first
        else
          conn[:claims].where(user_id: user_id, quest_id: quest_id, urn: ref).first
        end
      end

      def claim_alias(row) = "K#{row.fetch(:quest_seq)}"

      # ── the question tree (I48 `question-tree`) ──────────────────────────

      # The ONE reader of a question's tree position (Kquest::Queries::
      # QuestionTree). Every question verb resolves through it, so the
      # derived position, ancestry and descendants can never disagree.
      def question_tree = @question_tree ||= Kquest::Queries::QuestionTree.new(conn: conn)

      # Resolve a `Q<n>` reference to its position row within THIS quest — an
      # unknown alias is taught (`unknown-question`), never a silent nil
      # (T-LOCATE): the id slot is never empty.
      def find_question!(ref, tool:, param:)
        row = question_tree.by_alias(quest_id: quest_id, ref: ref.to_s.strip)
        refuse(tool, "unknown-question", id: question_ref_locate(ref, param)) unless row
        row
      end

      # A question's own address: `Q<n>` (the branch's alias — always there).
      def question_alias(row) = "Q#{row.fetch(:question_seq)}"

      # `Q<n>` plus the subject claim's `K<m>` WHEN it has one — never a bare
      # `K` with no number (the dangling-alias class §S6.2 forbids).
      def question_cell(row)
        claim_seq = row[:claim_seq]
        claim_seq ? "Q#{row.fetch(:question_seq)} (K#{claim_seq})" : "Q#{row.fetch(:question_seq)}"
      end

      # The claim cell alone: " (K12)" or "" — for a reply that already
      # names the question's alias.
      def claim_cell(row)
        row && row[:claim_seq] ? " (K#{row[:claim_seq]})" : ""
      end

      # The address of an EXISTING frontier row by its own rank: its subject
      # claim's K when it has one, else its `Q` (a claim-less duplicate-need
      # survivor has no K to name).
      def entry_ref(row)
        position = question_tree.position(entry_id: row.fetch(:id))
        return "the existing question" unless position # detached by a hand-made cycle: never a raw nil

        position[:claim_seq] ? "K#{position[:claim_seq]}" : question_alias(position)
      end

      # THE POSITION CELL (§S4.4): `beside ch.3 "…" · root` /
      # `beside ch.3 "…" · descent from Q7 (refinement, depth 2)` /
      # `unfiled · map root` / `unfiled · descent from Q11 (aspect, depth 1)`.
      # Derived from the tree reader's row — never re-walked here.
      def position_cell(row)
        on_map = row[:root_chapter_id].nil?
        where = on_map ? "unfiled" : "beside ch.#{row[:root_position]} \"#{row[:root_title]}\""
        tree = if row[:parent_seq]
                 "descent from Q#{row[:parent_seq]} (#{row[:expansion_kind]}, depth #{row[:depth]})"
               elsif on_map
                 "map root"
               else
                 "root"
               end
        "#{where} · #{tree}"
      end

      # The prompt's cell (BRIEF §6 L17): `beside ch.3 "…", root` /
      # `ch.3 "…", from Q7 refinement, depth 2` / `map root` /
      # `map, from Q11 aspect, depth 1`.
      def tree_cell(row)
        roots = row[:root_chapter_id].nil? ? "map" : "ch.#{row[:root_position]} \"#{row[:root_title]}\""
        if row[:parent_seq]
          "#{roots}, from Q#{row[:parent_seq]} #{row[:expansion_kind]}, depth #{row[:depth]}"
        elsif row[:root_chapter_id].nil?
          "map root"
        else
          "beside #{roots}, root"
        end
      end

      # The ONE node-address seam (BACKLOG H10): every claim-ref parameter
      # resolves here. `find_claim` is unchanged and sound (K0 → nil →
      # unknown-node); the seam's law is that the id slot is NEVER empty —
      # a blank/missing ref renders the frozen composed locate naming the
      # parameter and the top-level shape (the live audit row #6 — the
      # whole call wrapped as a fields: JSON string — rendered
      # `UNKNOWN-NODE:  does not exist` with the empty id before this).
      def find_node!(ref, tool:, param:)
        ref = ref.to_s.strip
        row = find_claim(ref)
        unless row
          locate = ref.empty? ? blank_param_locate(param) : ref
          refuse(tool, "unknown-node", id: locate)
        end
        row
      end

      # The composed locate for a MISSING parameter (the id slot is never
      # empty): names the parameter and the top-level shape the call must
      # take.
      def blank_param_locate(param, shape = "claim", exemplar = "K<n>")
        "(no #{param} in the call — pass the #{shape} alias at the top " \
        "level, e.g. #{param}:\"#{exemplar}\", never nested under fields:)"
      end

      # The locate for a `Q<n>` parameter: the same shape as the claim's, with
      # the question vocabulary (a missing alias names the shape it must take).
      def question_ref_locate(ref, param)
        ref = ref.to_s.strip
        ref.empty? ? blank_param_locate(param, "question", "Q<n>") : ref
      end

      # The advisory namespace of the per-quest allocation funnel — FROZEN
      # keying (I08 Grounds ruling 1; 0x6B71, "kq" in ASCII): key1 of the
      # two-int `pg_advisory_xact_lock` form, key2 being the stable Ruby-side
      # crc32 of the quest uuid masked to 31 bits (int4) below. Never reuse
      # this namespace for another advisory consumer.
      ALLOCATION_LOCK_NAMESPACE = 27_505

      # The per-quest ALLOCATION exclusion (the 2026-11-30 display-race fix,
      # rebuilt onto the advisory funnel by I08 after the original lock
      # re-rang the deadlock class it sat inside): batch tool calls run as
      # concurrent fibers, each in its own transaction on its own pooled
      # connection, so every allocate-then-insert pattern raced across batch
      # siblings — the live E-ordinal race (five concurrent evidence_adds
      # each counted only COMMITTED rows and all reported E158 while the rows
      # saved correctly), claims' quest_seq max+1 (the guard-lock rig's
      # documented residue), edge_add's derivation position, and
      # report_draft's version_seq — since I09 the range and canonical dedup
      # guards are conflict-idempotent (`ON CONFLICT DO NOTHING` + survivor
      # re-read: the loser refuses in-band even without the funnel), so the
      # funnel's OWN remaining duty is this max+1 allocation family plus the
      # duplicate-edge guard (no arbiter exists on the pair) — those stay
      # funnel-serialized. The exclusion
      # is the ADVISORY FUNNEL: a transaction-scope Postgres advisory lock
      # (pg_advisory_xact_lock, the two-int form — ALLOCATION_LOCK_NAMESPACE
      # + the crc32 key) keyed on the quest, taken inside the harness's
      # savepoint around the ALLOCATION+WRITE phase ONLY, never around wire
      # probes (the dedup embed probe stays outside — evidence_add's
      # hoisting is the precedent; the holds are pure-DB, milliseconds). NO
      # unlock code: the xact scope releases at the outer COMMIT or ROLLBACK
      # by itself; a savepoint rollback INSIDE the hold (the in-band refusal
      # case) releases it early — the IDENTICAL envelope the old quests-row
      # row lock had, verified side by side on PostgreSQL 18.7 (both release
      # at the savepoint rollback; both hold to the outer transaction's end
      # otherwise). The lock is session-reentrant (a same-transaction
      # re-acquire cannot self-block) and a cross-quest key collision is
      # harmless overserialization — the colliding writer waits only for the
      # holder's remaining millisecond hold. A sibling's count sees this
      # call's rows only after the outer commit, so the ordinals and the
      # allocations come out exact — the races above are STILL serialized,
      # byte-for-byte the same observable behavior; ONLY the lock OBJECT
      # changed. THE TRUE LAW (the digs are incident-20261129T1130Z, §The
      # deadlock dig, and incident-20261130T0215Z, the ring this lock's own
      # first shape re-closed):
      # never hold a lock across anything that can wait on another transaction,
      # and no domain row is a mutex — a row
      # that is both data and lock is a lock FK checks, audit writes, and
      # the database's own tuple-lock queue touch by accident, and the
      # tuple-lock queue forces weak-mode accessors behind queued FOR UPDATE
      # waiters regardless of app-level ordering, so the old comment's FALSE
      # law ("ONE root, ONE lock, taken first and alone ⇒ no ordering
      # divergence") could not hold. Rejected alternatives, one breath: an
      # in-process Mutex dies the day a second writer process appears; a
      # tuple lock on any domain row IS the incident.
      def with_quest_allocation_lock
        conn["SELECT pg_advisory_xact_lock(?, ?)",
             ALLOCATION_LOCK_NAMESPACE, Zlib.crc32(quest_id.to_s) & 0x7FFFFFFF].get
        yield
      end

      # The E-id display ordinal (I14's Grounds ruling — display layer, not
      # schema): dense row_number over the quest's evidence by (created_at, id).
      def evidence_ordinal(row)
        conn[:evidence]
          .where(user_id: user_id, quest_id: quest_id)
          .where(Sequel.lit("(created_at, id) <= (?, ?)", row.fetch(:created_at), row.fetch(:id)))
          .count
      end

      # ── the ONE cursor law (BACKLOG H3) ──────────────────────────────────

      # The cursor validator at every listing's `after:` boundary — ONE law
      # for list/search/source_list/frontier_list: `after.to_s` must match
      # ^[KECQ]\d+$ with the letter EQUAL to the listing's prefix and an
      # ordinal >= 1 (I48 `question-tree` admits Q — the question alias — for
      # the frontier listing; the class only WIDENS, so every K cursor that
      # ever worked still works).
      # Anything else — the live 2026-11-30 incident's cross-listing letter
      # (a K-cursor on an evidence listing reached Sequel's offset guard
      # raw), a bare ordinal, zero, blank — refuses with the frozen
      # invalid-cursor line. Returns the Integer ordinal; whether it
      # addresses a row the listing ISSUED is the caller's check, at its
      # own data (the issued-range law).
      def cursor_ordinal(after, prefix:)
        m = after.to_s.match(/\A([KECQ])(\d+)\z/)
        unless m && m[1] == prefix && m[2].to_i >= 1
          refuse_cursor(after, prefix: prefix)
        end
        m[2].to_i
      end

      # The ONE refusal composer behind invalid-cursor: the frozen line
      # lives in fixtures/list.md and the class reads `list` even from
      # search/source_list — the borrow is the design (no second copy
      # exists in their fixtures).
      def refuse_cursor(after, prefix:)
        refuse("list", "invalid-cursor", cursor: after.to_s, takes: CURSOR_TAKES.fetch(prefix))
      end

      # Below 1 — and any non-Integer (nil, "3") — addresses no row the
      # evidence listing issued: nil, so Sequel's negative-offset guard is
      # unreachable from any caller (the listing tools refuse in-band
      # instead; BACKLOG H3).
      def evidence_by_ordinal(ordinal)
        return nil unless ordinal.is_a?(Integer) && ordinal >= 1

        conn[:evidence]
          .where(user_id: user_id, quest_id: quest_id)
          .order(:created_at, :id)
          .offset(ordinal - 1).limit(1).first
      end

      # ── the ONE parcel rendering (BACKLOG H7) ────────────────────────────

      # The parcel header: the chunk id (the fetch handle), the chunk's
      # source C-id (the src token — the source the model re-addresses the
      # read by), and the ABSOLUTE document byte range (the cite handle).
      # ONE rendering: BOTH read tools render through it, and the frozen
      # ```text answer block in source_read.md / source_grep.md is its
      # byte pin.
      def parcel_header(chunk, c_id)
        "chunk #{chunk.fetch(:id)} src=#{c_id} " \
        "bytes [#{chunk.fetch(:byte_start)},#{chunk.fetch(:byte_end)})"
      end

      # The rendered parcel: header + the chunk's text chomped, so parcels
      # join with EXACTLY one blank line whatever trailing newline the
      # chunk's own bytes carry.
      def parcel(chunk, c_id)
        "#{parcel_header(chunk, c_id)}\n#{chunk.fetch(:text).chomp}"
      end

      # Mint the quest-salted claim urn (I01 DR-06, the pipeline fixture's
      # own derivation): kb:claim: + base58(sha256(quest_id || canonical)).
      def mint_claim_urn(canonical_text)
        require "digest"
        "kb:claim:" + Kquest::Pipeline::Base58
          .encode(Digest::SHA256.digest("#{quest_id}#{canonical_text}"))[0, 10]
      end

      # The frozen canonical normalizer (the GENERATED column's definition —
      # the same mirror PipelineFixtures carries).
      def canonicalize(text)
        text.gsub(/[ \t\n\r\f\v]+/, " ").strip
          .gsub(/\A[ \t\n\r\f\v]+|[ \t\n\r\f\v]+\z/, "")
          .unicode_normalize(:nfc)
      end
    end
  end
end
