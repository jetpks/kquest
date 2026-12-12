# frozen_string_literal: true

require "digest"
require "stringio"
require "uri"
require "cgi"

module Kquest
  module Pipeline
    # The fixture-injected fetch body (the network leg is ENTRY 3's
    # web_fetch tool — I08 §7's single ingestion door; this body never
    # touches Exa or any key). Registers a content-addressed source:
    #
    #   canonical_url  = CanonicalUrl.call(url)
    #   urn            = "kb:src:" + base58(sha256(canonical_url || snapshot_sha))[0,10]
    #   idem key       = "fetch:<user_id>:<urn>"   (USER-scoped — one source
    #                   serves many quests; D3 fetch-once is per user)
    #
    # The two blobs ride Kquest::BlobUploader's locations (snapshot at
    # `snapshots/<user>/<urn>`, raw at `raw/<user>/<fetch_id>`); the job row
    # is minted COMPLETE inside the source-registration transaction
    # (bookkeeping for work that just happened — a failed fetch leaves no
    # row; the caller retries the whole body). No usage row: web-call budget
    # is the web ops' ledger, not token spend.
    #
    # The production chain (plan-20261129T052210Z-chunk-chain ENTRY 1 §1):
    # the SAME transaction also mints the source's CHUNK job (the default
    # strategy — the sole chunk_strategies row), pushed after the transaction
    # commits. A fetched source is chunkable the moment the door returns;
    # zero hand-minted jobs.
    module FetchBody
      module_function

      # The 2026-11-27 shakedown fix (the briefing agent's own bug report:
      # "~24/33 fetches landed, the deadlocked ones succeeded on retry"):
      # the harness executes a turn's tool calls CONCURRENTLY, so parallel
      # agenda_stage/web_fetch calls used to race the check-then-insert —
      # both pass `existing`, both insert, one takes uq_sources_user_urn
      # (PG::UniqueViolation), and cross-ordering transactions occasionally
      # cycle (PG::TRDeadlockDetected). The insert is now CONFLICT-TOLERANT
      # (ON CONFLICT (user_id, urn) DO NOTHING + re-select — the race's loser
      # degrades to exactly the intended "already staged, membership
      # registers" path), and the one residual class (deadlock) rides a
      # bounded retry: transient serialization noise retries instead of
      # teaching the agent a fake failure.
      DEADLOCK_RETRY_CAP = 3

      def call(user_id:, url:, title:, role:, snapshot_text:, raw_body:,
               quest_id: nil, phase_id: nil, published_at: nil,
               conn: Kquest::App["db.gateway"].connection)
        raise Error, "unknown source role: #{role.inspect}" unless %w[citable agenda].include?(role)

        # The SYNTHESIZED title (I15 D2, BACKLOG H6 — the 2026-11-30 operator
        # ruling): a fetch whose title extraction yields empty/blank/nil
        # saves with the composed `host · basename` form — ONE non-empty
        # title string for every consumer, so ck_sources_title_nonempty is
        # unreachable from either door. Applied at the ONE door; the given
        # (non-blank) title is stored verbatim.
        title = synthesize_title(url) if title.to_s.strip.empty?

        canonical = CanonicalUrl.call(url)
        snapshot_sha = Digest::SHA256.hexdigest(snapshot_text)
        raw_sha = Digest::SHA256.hexdigest(raw_body)
        urn = "kb:src:" + Base58.encode(Digest::SHA256.digest(canonical + snapshot_sha))[0, 10]
        idem_key = "fetch:#{user_id}:#{urn}"

        attempt = 0
        begin
          attempt += 1
          result = conn.transaction do
            register(user_id:, url:, title:, role:, snapshot_text:, raw_body:,
                     quest_id:, phase_id:, published_at:, conn:,
                     canonical:, snapshot_sha:, raw_sha:, urn:, idem_key:)
          end
          # The chunk job is minted INSIDE the ingestion transaction with
          # `push: false` and pushed ONLY after the transaction commits: a
          # queue body must never run against an uncommitted row (the Inline
          # processor runs it in-request under test; the worker dequeues it
          # in production). The deadlock-retry loop retries the WHOLE body —
          # a failed attempt's mint rolled back with it, so only a successful
          # attempt's mint is pushed here.
          if (chunk_job_id = result.delete(:chunk_job_id))
            push_chunk_job(chunk_job_id)
          end
          result
        rescue Sequel::SerializationFailure
          raise if attempt >= DEADLOCK_RETRY_CAP
          retry
        end
      end

      def register(user_id:, url:, title:, role:, snapshot_text:, raw_body:,
                   quest_id:, phase_id:, published_at:, conn:,
                   canonical:, snapshot_sha:, raw_sha:, urn:, idem_key:)
        existing = conn[:sources].where(user_id: user_id, urn: urn).first
        if existing
          # Content-address dedup: same user + same bytes → same source.
          # The requesting quest's membership still registers (one source
          # serves many quests); the blobs are already durable (same urn
          # ⇒ same snapshot bytes).
          return stage_existing(conn, existing: existing, user_id: user_id,
                                quest_id: quest_id, phase_id: phase_id,
                                urn: urn, idem_key: idem_key)
        end

        fetch_id = Kquest::Identity.uuid_v7
        # floor(6): timestamptz stores microseconds — the created flag's
        # equality check round-trips exactly.
        fetched_at = Time.now.floor(6)
        Kquest::BlobUploader.store(StringIO.new(snapshot_text), kind: :snapshot, user: user_id, source_urn: urn)
        Kquest::BlobUploader.store(StringIO.new(raw_body), kind: :raw, user: user_id, fetch_id: fetch_id)

        # ON CONFLICT (user_id, urn) DO NOTHING: a concurrent stage of the
        # same content that won the race degrades to the dedup path below —
        # re-select, register membership against the WINNER's row, mint the
        # job row. Never a UniqueViolation. The `created` flag reads back
        # through this insert's own microsecond-precise fetched_at: true
        # only when OUR row is the one that landed.
        conn[:sources].insert_conflict(target: [:user_id, :urn], do_nothing: true).insert(
          user_id: user_id,
          url: url,
          canonical_url: canonical,
          urn: urn,
          title: title,
          role: role,
          published_at: published_at,
          fetched_at: fetched_at,
          snapshot_sha256: snapshot_sha,
          raw_sha256: raw_sha,
          # the byte count (ENTRY 2: the char twin died with the evidence
          # FK flip — the byte count is the coordinate base the chunker,
          # the serve receipts, and every citation address).
          snapshot_byte_count: snapshot_text.bytesize
        )
        row = conn[:sources].where(user_id: user_id, urn: urn).first
        source_id = row.fetch(:id)
        created = row.fetch(:fetched_at) == fetched_at
        register_membership!(conn, quest_id, source_id, user_id)
        mint_fetch_row!(conn, fetch_id, user_id, quest_id, phase_id, idem_key, source_id)
        # The production wiring (plan ENTRY 1 §1): the source's chunk job is
        # minted in the SAME ingestion transaction — a fetched source is
        # chunkable the moment the door returns; zero hand-minted jobs.
        chunk_job_id = mint_chunk_job!(conn, user_id: user_id, quest_id: quest_id,
                                       phase_id: phase_id, source_id: source_id)
        {source_id: source_id, urn: urn, created: created, title: title,
         chunk_job_id: chunk_job_id}
      end

      # THE EXISTING-BRANCH's own lines — the ONE copy (I62 D1): the
      # membership (insert_ignore on the pk — the race's arbiter), the fetch
      # bookkeeping row (the idem noop when the user's row is already there;
      # the conflict-tolerant mint otherwise — mint_fetch_row!), and the
      # chunk job (minted unless a pending/running/complete row pins the
      # SOURCE-scoped key — chunk:<strategy>:src:<id>: a source chunked in
      # ANY quest is chunked; an un-chunked one gets its job minted, D3).
      # `register`'s existing branch calls it; the attach door runs the same
      # lines in its own transaction.
      def stage_existing(conn, existing:, user_id:, quest_id:, phase_id:, urn:, idem_key:)
        register_membership!(conn, quest_id, existing[:id], user_id)
        # The fetch bookkeeping row: the idem noop when the user's row is
        # already there; the conflict-tolerant mint otherwise (D10's
        # measured race — the loser degrades to the noop, never a raw class).
        mint_fetch_row!(conn, Kquest::Identity.uuid_v7, user_id, quest_id, phase_id,
                        idem_key, existing[:id]) unless conn[:embed_jobs].where(idem_key: idem_key).first
        # The production wiring (plan ENTRY 1 §1) on the DEDUP path too —
        # BEFORE the return: a re-stage of a pre-fix source self-heals
        # through the door (agenda_stage re-staging is legal where
        # web_fetch's DUPLICATE-FETCH refusal is not); an already-chunked
        # source's mint is the idem noop (J-IDEM).
        chunk_job_id = mint_chunk_job!(conn, user_id: user_id, quest_id: quest_id,
                                       phase_id: phase_id, source_id: existing[:id])
        {source_id: existing[:id], urn: urn, created: false,
         title: existing[:title], chunk_job_id: chunk_job_id}
      end

      # THE ATTACH DOOR (I62 D1 — operator ruling E26 (1)): a URL the user
      # already saved — in ANOTHER quest — becomes THIS quest's source from
      # the SAVED snapshot row: ONE transaction over stage_existing's own
      # lines (the membership, the fetch bookkeeping row, the chunk job),
      # the chunk job pushed after the commit exactly as `call` does. The
      # saved row is found by (user_id, canonical_url) — never by a derived
      # urn (the urn hashes the snapshot; the row already carries it).
      def attach(user_id:, source:, quest_id:, phase_id:,
                 conn: Kquest::App["db.gateway"].connection)
        urn = source.fetch(:urn)
        idem_key = "fetch:#{user_id}:#{urn}"
        result = conn.transaction do
          stage_existing(conn, existing: source, user_id: user_id, quest_id: quest_id,
                         phase_id: phase_id, urn: urn, idem_key: idem_key)
        end
        # The chunk job rides `call`'s own law: minted inside the
        # transaction with `push: false` and pushed ONLY after the commit (a
        # queue body must never run against an uncommitted row).
        push_chunk_job(result[:chunk_job_id]) if result[:chunk_job_id]
        result
      end

      # The title composer (I15 D1, BACKLOG H6): pure, module_function —
      # `host · basename` (the middle dot ` · ` is the frozen joiner), the
      # host alone when the path has no basename, the basename alone when
      # the host is blank, and the URL itself (truncated) as the last
      # resort — ALWAYS a non-blank String ("untitled" at the very floor).
      def synthesize_title(url)
        uri = begin
          URI.parse(url.to_s)
        rescue URI::InvalidURIError
          nil
        end
        host = uri&.host.to_s.sub(/\Awww\./, "")
        basename = begin
          segment = uri&.path.to_s.split("/").reject(&:empty?).last.to_s
          CGI.unescape(segment)
        rescue ArgumentError
          segment
        end
        # A decode failure keeps the RAW segment (D1 — the I15 judge-applied
        # remedy): CGI.unescape does NOT raise on percent-encoded bytes that
        # are not UTF-8 (legacy Latin-1 URLs) — it returns an invalid-UTF-8
        # string, and the squeeze below would raise the harness's TERMINAL
        # ArgumentError on it (no audit row, no tool result). The raw
        # segment is the honest title; the composer stays total.
        basename = segment unless basename.to_s.valid_encoding?
        basename = basename.gsub(/\s+/, " ").strip
        basename = nil if basename.empty? || basename == "." || basename == ".."
        basename = basename[0, 120] if basename

        return "#{host} · #{basename}" if !host.empty? && basename
        return host unless host.empty?
        return basename if basename

        url.to_s.strip[0, 120].empty? ? "untitled" : url.to_s.strip[0, 120]
      end

      # The chunk-job mint (plan ENTRY 1 §1). `quest_id: nil` mints NOTHING
      # (documented law): a membership-less source is inert — ChunkBody is
      # quest-scoped by the membership join; the first quest stage of it
      # registers membership and mints on the dedup path.
      #
      # Conflict tolerance (the landed FetchBody race law, applied to the
      # new mint): concurrent identical stages race the idem-key
      # check-then-insert against uq_embed_jobs_idem_active (a PARTIAL
      # unique index, WHERE state <> 'failed'). The mint rides a SAVEPOINT so
      # the race's loser degrades to the idem noop — re-select, no push of
      # its own (the winner's row and push cover it) — NEVER a tool failure:
      # without the savepoint the UniqueViolation would abort the WHOLE
      # ingestion transaction. The loser's re-select runs after the winner's
      # commit (the loser's insert blocked on the winner's in-flight row),
      # so it observes the row; the loser returns nil — nothing to push.

      def mint_chunk_job!(conn, user_id:, quest_id:, phase_id:, source_id:)
        return nil unless quest_id

        strategy_id = Enqueue.default_strategy_id(conn)
        begin
          result = conn.transaction(savepoint: true) do
            Enqueue.chunk(strategy_id: strategy_id, quest_id: quest_id, user_id: user_id,
                          phase_id: phase_id, source_id: source_id, conn: conn, push: false)
          end
          result && result.fetch(:id)
        rescue Sequel::UniqueConstraintViolation
          # The race's loser: the winner's row + push cover it. Re-select for
          # the record (by columns — the key derivation lives in Enqueue),
          # push NOTHING of our own.
          conn[:embed_jobs]
            .where(kind: "chunk", strategy_id: strategy_id, source_id: source_id)
            .where(Sequel[:state] =~ %w[pending running complete])
            .first
          nil
        end
      end

      # The fetch bookkeeping row, CONFLICT-TOLERANT on BOTH branches (I62
      # D10 — the measured race): once web_fetch's served gate died, two
      # racing calls of one never-saved url both reach the fresh path with
      # the race window open — each racer's top-of-register check runs
      # BEFORE its sources insert (which serializes the racers on the
      # winner's uncommitted tuple), so the LOSER still walks the fresh
      # path — and its unguarded bookkeeping insert hit
      # uq_embed_jobs_idem_active (a raw Sequel::UniqueConstraintViolation
      # aborting the whole ingestion, reproduced RED before the fix). The
      # mint rides a SAVEPOINT and rescues the violation — the race's loser
      # degrades to the idem noop (the winner's row IS the bookkeeping;
      # nothing of our own to mint or push — the fetch already happened) —
      # mint_chunk_job!'s own shape. The ONE mint_complete_row! call.
      def mint_fetch_row!(conn, job_id, user_id, quest_id, phase_id, idem_key, source_id)
        conn.transaction(savepoint: true) do
          mint_complete_row!(conn, job_id, user_id, quest_id, phase_id, idem_key, source_id)
        end
        job_id
      rescue Sequel::UniqueConstraintViolation
        # The race's loser: the winner's committed row is the fetch
        # bookkeeping. Re-select for the record; nothing to push.
        conn[:embed_jobs].where(idem_key: idem_key).first
        nil
      end

      # The post-commit push. Inside an Async reactor (both tool doors are —
      # the quest worker drives them) the TEST-env Inline processor's dispatch
      # parks the CALLER in Async::Idler#wait until the reactor's load drops
      # below its threshold — and a reactor with a busy polling loop (the
      # briefing worker's; load pinned at ~0.99) NEVER goes idle, so a
      # blocking push wedged the door past the tool deadline (the
      # 2026-11-29 briefing-exchange hang: the tool call never returned, the
      # await! assertion cancelled the reactor mid-transaction, and the
      # leaked open transactions deadlocked the teardown). So under a reactor
      # the push is dispatched as a DETACHED sibling task: the door returns
      # immediately, the body runs when the reactor has capacity, and a push
      # that never lands is healed by the Backfill sweep's stale-pending
      # re-push (Grounds ruling 4) — the at-least-once law holds. Outside a
      # reactor (the pipeline tests, the plain Sync dispatch) the push runs
      # synchronously: the door returns with the chain already run.
      # THE PUSH SEAM (2026-11-29 live fix, second ruling): the shape is
      # QUEUE-KINDED, not universal.
      #   • In-request queues (the test env's Inline processor) dispatch the
      #     body inside the pushing context — a SYNCHRONOUS push would park
      #     the tool fiber on the Inline Idler's load gate (the
      #     briefing-exchange deadlock), so the push detaches as a child
      #     task: the tool task completes only when the push (and its
      #     in-request chain) settles — the suite's chain tests rely on it.
      #   • Redis-backed queues (dev/prod) are a fast producer write with NO
      #     Idler — push SYNCHRONOUSLY: the write lands before the tool call
      #     returns and can never be lost to the engine's turn-task teardown
      #     (live-exposed: a detached child died with the parent stop; the
      #     minted row sat pending for the 120s stale-pending sweep heal —
      #     the model's reads hit the unchunked window for two full minutes).
      #     A transient child was tried and REJECTED: transient children do
      #     not block the parent from finishing, so the in-request queue's
      #     materialization window closes before the chain tests can see it.
      def push_chunk_job(job_id)
        if Async::Task.current? && inline_queue?
          Async::Task.current.async do
            Enqueue.push(job_id, status: Enqueue::RESULT_CREATED)
          rescue StandardError => e
            Console.logger.error(self, "deferred chunk-job push failed: #{e.class}: #{e.message}")
          end
          nil
        else
          # Redis queues: Enqueue.push rides a FRESH producer per push (the
          # boot-built Server's pooled connection silently drops writes from
          # the tool-task context — the 2026-11-29 vanishing-push hunt).
          Enqueue.push(job_id, status: Enqueue::RESULT_CREATED)
          nil
        end
      end

      # The test env registers the Inline processor; dev/prod register the
      # redis producer. The class check is the ONE seam that distinguishes
      # in-request dispatch from queue dispatch.
      def inline_queue?
        Kquest::App["job_queue"].is_a?(Async::Job::Processor::Inline)
      end

      def register_membership!(conn, quest_id, source_id, user_id)
        return unless quest_id

        # insert_ignore (ON CONFLICT DO NOTHING): pk (quest_id, source_id) —
        # a repeat registration is a no-op, never an error. (Sequel's
        # insert_ignore is a dataset modifier: insert_ignore.insert(...).)
        conn[:quest_sources].insert_ignore.insert(
          quest_id: quest_id, source_id: source_id, user_id: user_id
        )
        nil
      end

      def mint_complete_row!(conn, job_id, user_id, quest_id, phase_id, idem_key, source_id)
        now = Time.now
        conn[:embed_jobs].insert(
          id: job_id,
          user_id: user_id,
          quest_id: quest_id,
          phase_id: phase_id,
          kind: "fetch",
          state: "complete",
          idem_key: idem_key,
          source_id: source_id,
          total_items: 1,
          done_items: 1,
          started_at: now,
          ended_at: now
        )
        nil
      end
    end
  end
end
