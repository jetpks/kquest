# frozen_string_literal: true

require_relative "briefing_contract"
require_relative "phase_contract"

module Kquest
  module Orchestrator
    # The repair chat's prompt assembly (I06-RS A2): the BriefingContract
    # SHAPE (`assemble_context`/`terminal?`/`max_turns`) bound to an open
    # RepairSession's binding phase. Subclasses BriefingContract for the
    # durable-conversation reader (L7 — the ledger blob's `operator`/`final`/
    # `tool_result` lines, the wire rebuild, the salvage/delta skips) and the
    # terminal shape — the exchange loop's halves are identical; only the
    # INSTRUCTION assembly is the repair session's own:
    #   1. the REPAIR PROMPT LAW (a frozen constant — the design table's own
    #      words: repair/stewardship only, NOT a general quest chat; execute
    #      the operator's repair directive, not phase work; end each turn
    #      with a repair summary + a resumeability opinion),
    #   2. the THREE-ZERO DEFINITIONS (defined ONCE in PhaseContract —
    #      referenced here, never re-worded),
    #   3. the carried STOP MARKERS as provenance (the `carried_stop_markers`
    #      seam over `phases.result` — the failing stop marker rides with
    #      every prior marker, the PhaseContract pattern),
    #   4. the status/gate parity surface (the eight parity fields — the
    #      three zeros are IN them) AND the inherited boundary state (the
    #      `TOPIC:` line, the staged agenda, the topic questions, the θ
    #      preference) — I51 `briefing-pen` adds the subject this prompt never
    #      had; a session that does not know what it stewards is a defect on its
    #      own. The agenda is read, never assumed.
    # BriefingContract itself is untouched (byte-preservation by
    # construction); no phase_task_text row is required — the repair law is
    # a frozen constant, never seeded config (the phase-less paused quest
    # edge serves repair through the round-one phase open_session! mints).
    class RepairContract < BriefingContract
      # The REPAIR PROMPT LAW (frozen — the design table's own words).
      REPAIR_PROMPT_LAW = <<~TEXT.strip
        REPAIR SESSION: this is a directed REPAIR/STEWARDSHIP conversation, NOT a general quest chat. Execute the operator's repair directive — not phase work. End each turn with a repair summary (what you changed and why) and a resumeability opinion (whether the quest is ready to resume, and which checks hold or fail).
      TEXT

      private

      # THE SUBJECT, WHICH THIS PROMPT NEVER HAD (I51 `briefing-pen`, Spec
      # §S2.1; the operator-reported defect
      # notes/finding-20261207T0618Z-repair-session-has-no-topic.md): the WHOLE
      # inherited boundary block — `TOPIC:` + `AGENDA STAGED` + `TOPIC
      # QUESTIONS` + the `STANCE:` line. A stewardship session must know what it
      # stewards, and it must state honestly when there is no agenda (`AGENDA
      # STAGED: none yet` is the inherited render — a repair session is not phase
      # work and must not assume an agenda exists). The 2026-11-28 shakedown was
      # this same defect one phase kind over; the fix had been applied to work
      # phases only.
      def instructions
        [REPAIR_PROMPT_LAW, zero_laws, carried_stop_markers_text, status_surface,
         boundary_state]
          .compact.join("\n")
      end

      # The zero DEFINITIONS — referenced from PhaseContract, never
      # re-worded (the one definition, three consumers: the phase prompt,
      # this contract, the turn-end remediation message). The parent-count
      # law rides BESIDE it (I60 D4 — the third home; the frozen constant is
      # not re-worded).
      def zero_laws
        "GRAPH ZERO LAWS: #{PhaseContract::THREE_ZERO_DEFINITIONS}. " \
          "#{PhaseContract::UNDER_PARENTED_LAW}"
      end

      # The carried STOP MARKERS as provenance (the PhaseContract pattern
      # over the durable `phases.result` markers, read as TEXT and
      # JSON-parsed — the jsonb→ruby typing varies by extension load order;
      # the text form is the honest constant). The FAILING stop marker rides
      # with every prior marker — the repair agent sees exactly why the quest
      # left the rails.
      def carried_stop_markers_text
        markers = @conn[:phases].where(quest_id: quest_id).exclude(result: nil)
                                .order(:created_at)
                                .select(Sequel.lit("result::text AS result_text")).to_a
                                .filter_map { |row| parse_marker(row.fetch(:result_text)) }
                                .map do |stop|
          "PROCESS_STOP: #{stop['rule_id']} at phase #{stop['phase_no']} " \
            "(#{stop['phase_kind']}) — #{stop['reason']} — " \
            "#{PhaseContract::STOP_LABEL} #{stop['route']}"
        end
        return nil if markers.empty?

        "STOP MARKERS (provenance — why the quest left the rails): #{markers.join(' | ')}"
      end

      def parse_marker(text)
        hash = JSON.parse(text.to_s)
        hash && hash["stop"]
      rescue JSON::ParserError, TypeError
        nil
      end

      # The status/gate parity surface — the eight parity fields exactly (the
      # three zeros are IN the set). The boundary block (the topic and the
      # artefacts) rides BESIDE it, from the inherited `boundary_state`: the
      # session's CONTEXT is the briefing's, while its WORK is still the
      # operator's directive, never phase work (the law above). The base's
      # "no agenda_staged, no briefing boundary state" is no longer true and
      # this comment records why it stopped being true.
      def status_surface
        snapshot = Kquest::Queries::StatusSnapshot.new(conn: @conn)
        status = snapshot.status_fields(user_id: user_id, quest_id: quest_id)
        defects = Kquest::Queries::DefectsBlock.call(conn: @conn, quest_id: quest_id)
        # I60 D5: the repair prompt OPENS to the list of the claims it was
        # asked to fix (the finding §8: thirteen claims read one at a time
        # because the counts named no claim) — the block rides the STATUS
        # surface while a zero is red, never a second composer.
        base = "STATUS: #{status.map { |k, v| "#{k}=#{v}" }.join(' ')}"
        defects ? "#{base}\n#{defects}" : base
      end
    end
  end
end
