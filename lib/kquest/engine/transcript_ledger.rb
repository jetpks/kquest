# frozen_string_literal: true

require "json"
require "pathname"

module Kquest
  module Engine
    # The L8 verbatim transcript (I04 §2.1, R-013): appends the session's
    # transcript to the CHECK-law blob location
    # `sessions/<session-uuid>/transcript.jsonl` — the layout's SINGLE home is
    # `Kquest::BlobUploader.location_for(:transcript, session_id:)` — and
    # stores that location in `sessions.transcript_blob_key` (CHECK-satisfying).
    # Writes `tool_calls` rows in the same transaction as the mutation (the
    # ToolHarness's transaction; I01 §3.15). Persists SALVAGED partials as
    # audit — never auto-appended to the live history (FM-13/FM-15).
    #
    # The append IO seam mirrors the uploader's env switch (the digest seam:
    # Shrine storages are IN-MEMORY in test): in-memory in test env (hermetic
    # suite), append-mode files at the uploader's dev/prod store root
    # otherwise.
    class TranscriptLedger
      # Append-mode sink. In test: a Hash of location → String. Otherwise:
      # files under the store root the uploader itself uses in dev/prod.
      class MemorySink
        attr_reader :blobs

        def initialize = @blobs = {}

        def append(location, bytes) = (@blobs[location] = (@blobs[location] || +"") + bytes)
        def read(location) = @blobs[location]
        def size(location) = (@blobs[location] || "").bytesize
      end

      class FileSink
        def initialize(root) = @root = Pathname(root)

        def append(location, bytes)
          path = @root.join(location)
          path.parent.mkpath
          path.open("a") { |f| f.write(bytes) }
          nil
        end

        def read(location) = @root.join(location).read
        def size(location) = @root.join(location).size
      end

      def self.build_sink
        if Hanami.env?(:test)
          MemorySink.new
        else
          storage = Kquest::BlobUploader.storages.fetch(:store)
          FileSink.new(storage_root(storage))
        end
      end

      # The store storage's filesystem root, across the Shrine generations the
      # template's uploader has run under: Shrine 3's FileSystem exposes
      # #directory (a Pathname); #folder was the very-old opt-in; #root is the
      # Shrine 2 name. Found by the 2026-11-27 shakedown run — 20 iterations
      # of suite runs never hit this because test envs use MemorySink (the
      # uploader's in-memory test storage); the first real dev worker did.
      def self.storage_root(storage)
        if storage.respond_to?(:directory) then storage.directory
        elsif storage.respond_to?(:folder) then storage.folder
        elsif storage.respond_to?(:root) then storage.root
        else
          raise ArgumentError,
                "cannot resolve the transcript root from storage " \
                "#{storage.class} — expected a FileSystem-style storage"
        end
      end

      # conn: the Sequel connection; session: the tenancy hash
      # ({id:, user_id:, quest_id:, phase_id:, model:}); sink: an append
      # sink (built per env by default; injectable for tests).
      def initialize(conn:, session:, sink: TranscriptLedger.build_sink)
        @conn = conn
        @session = session
        @sink = sink
        @location = Kquest::BlobUploader.location_for(:transcript, session_id: session.fetch(:id))
        @buffer = +""
        @buffered_salvage = false
        register_key!
      end

      attr_reader :location, :sink

      # The transcript's live byte size (StreamWatch's growth input).
      def bytes = @sink.size(@location)

      # ── stream-event observation (the loop yields every event here) ────
      # Events buffer; the turn transaction flushes them — the transcript
      # append lands atomically with the turn's spend rows.

      def observe(event)
        case event.type
        when :text_delta then buffer({type: "text_delta", text: event.delta})
        when :thinking_delta then buffer({type: "thinking_delta", thinking: event.delta})
        when :tool_call_start then buffer({type: "tool_call_start", tool_call: event.tool_call})
        when :tool_call_end then buffer({type: "tool_call_end", tool_call: event.tool_call})
        when :error
          # A salvage terminal (FM-13/FM-15): the partial is AUDIT — marked as
          # such on its own line type, never merged into live history. (The
          # terminal events carry the partial in `message`, not `partial`.)
          partial = event.message || event.partial
          @buffered_salvage = true
          buffer({type: "salvage", message: partial&.to_h})
        end
        nil
      end

      # The turn transaction's ledger write: everything observed this turn
      # (verbatim) plus the final message.
      def append_turn(final:, turn:, stop_reason: nil)
        buffer({type: "final", turn: turn, stop_reason: stop_reason, message: final&.to_h})
        flush_buffer!
        nil
      end

      # Persist the salvage buffer on a failure path (the loop's rescue arm):
      # the salvaged partial + its usage were observed via `:error` — they
      # land as audit even though the turn raised.
      def flush_salvage!
        flush_buffer! if @buffered_salvage
        nil
      end

      # A cancelled turn appends NOTHING (FM-19: the half-streamed turn is
      # never appended; no phantom terminal).
      def drop_buffer!
        @buffer.clear
        @buffered_salvage = false
        nil
      end

      # The operator turn's transcript line (I18 the §8 amendment): ONE
      # `{type: "operator", body: …}` JSONL line, buffered + flushed — its own
      # write (not a turn transaction's), landed by the WORKER at consume time
      # (the web process never writes the blob; the operator's turn enters the
      # audit where the agent's turns do). The blob's location/sink law is
      # unchanged.
      def append_operator!(body:)
        buffer({type: "operator", body: body})
        flush_buffer!
        nil
      end

      # The engine's kept-tool-call TEACHING line (FM-27, 2026-11-29): ONE
      # `{type: "teaching", body: …}` JSONL line, buffered + flushed on its
      # own — what the model was TAUGHT, in stream order (the corrective
      # user message the driver appended after a kept_tool_calls leak; the
      # leak's own turn is the `final` line before it, engine_metadata and
      # all). Its own write, never part of a turn transaction: the teaching
      # happens after the turn's append, like the operator line.
      def append_teaching!(body:)
        buffer({type: "teaching", body: body})
        flush_buffer!
        nil
      end

      # The tool RESULT line (the verbatim transcript's tool results — the
      # refusal texts included). The ToolHarness calls this next to its audit
      # row, inside the same transaction.
      def record_tool_result!(tool:, args:, content:, is_error:)
        buffer({type: "tool_result", tool: tool, args: args, content: content, is_error: is_error})
        nil
      end

      # The `tool_calls` audit row (E-AUDIT): written by the ToolHarness
      # INSIDE its same-transaction Sequel transaction. seq is per session
      # (uq_tool_calls_session_seq); ok/error shape law per I01
      # (ok ⇒ error_class nil; !ok ⇒ error_class present).
      # The 2026-11-28 shakedown fix (the agent's own bug report: READ tools
      # died on uq_tool_calls_session_seq at seq 1 AND 2): the harness
      # executes a turn's tool calls CONCURRENTLY, and max+1 raced — two
      # tools read the same max, both inserted the same seq, one took the
      # unique violation. This wedged EVERY tool call (reads included),
      # which is why no claim/evidence node ever landed and SR-08 burned
      # the caps. The seq allocation now retries on the conflict,
      # recomputing max each attempt — a cosmetic ordering value must never
      # wedge an audit write. (seq may carry gaps under contention;
      # uniqueness is the law, contiguity is not.)
      SEQ_RETRY_CAP = 5

      def record_tool_call!(tool:, op: nil, args:, result:, ok:, error_class: nil)
        # Each attempt inside its OWN SAVEPOINT: this write runs in the
        # harness's OUTER transaction (the audit lands after the tool's
        # savepoint), and a unique violation WITHOUT a savepoint aborts the
        # WHOLE outer transaction — the retry then hits "current transaction
        # is aborted" (the agent's 'failed transaction state' report; the
        # harness's audit row never lands either). A savepoint per attempt
        # keeps the outer transaction healthy: the violation rolls back to
        # the savepoint, the recompute sees the committed winner, the audit
        # lands.
        attempt = 0
        begin
          attempt += 1
          @conn.transaction(savepoint: true) do
            seq = @conn[:tool_calls].where(session_id: @session.fetch(:id)).max(:seq).to_i + 1
            insert_tool_call_row(seq, tool: tool, op: op, args: args, result: result,
                                 ok: ok, error_class: error_class)
          end
        rescue Sequel::UniqueConstraintViolation
          raise if attempt >= SEQ_RETRY_CAP
          retry
        end
        nil
      end

      def insert_tool_call_row(seq, tool:, op:, args:, result:, ok:, error_class:)
        # jsonb columns take explicit-cast literals (raw Sequel inserts bind
        # Hashes only through the pg_json extension — the cast keeps this
        # dependency-free).
        @conn[:tool_calls].insert(
          user_id: @session.fetch(:user_id), quest_id: @session.fetch(:quest_id),
          session_id: @session.fetch(:id), seq: seq,
          tool: tool, op: op,
          args: Sequel.lit("?::jsonb", JSON.generate(args)),
          result: Sequel.lit("?::jsonb", JSON.generate(result)),
          ok: ok, error_class: error_class
        )
        nil
      end

      private

      def buffer(line)
        @buffer << JSON.generate(line) << "\n"
        nil
      end

      def flush_buffer!
        @sink.append(@location, @buffer) unless @buffer.empty?
        @buffer = +""
        @buffered_salvage = false
        nil
      end

      # Store the CHECK-satisfying location on the session row (idempotent;
      # the CHECK `^sessions/<uuid>/transcript\.jsonl$` is I01 law — this
      # value conforms to the schema, never the reverse).
      def register_key!
        @conn[:sessions].where(id: @session.fetch(:id))
                        .update(transcript_blob_key: @location)
        nil
      end
    end
  end
end
