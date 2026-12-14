# frozen_string_literal: true

require "json"
require "bigdecimal"
require_relative "stop_rules"
require_relative "state"

module Kquest
  module Routing
    # THE ONE BUILDER (I67 `quest-state`): `State.build(conn:, …)` reads the database through the
    # EXISTING readers and the `v_*` views and answers a State. It is the only code in
    # `Kquest::Routing` that sees a connection — the decider never does. Sequential on ONE
    # connection; every derivation here is the landed GuardValues fact by fact (the oracle's
    # end-to-end set proves each field EQUAL to the landed resolver on the walker's plants).
    #
    # The CPU-heavy phases (the outline on a large quest) yield through an INJECTED `yielder:`
    # every `YIELD_STRIDE` outline cells walked — the default yields to the reactor when the
    # caller runs inside an Async task (`Async::Task.current.yield` — the reactor-brokered yield,
    # Ruby quest K18) and is a NO-OP otherwise (the house `sleeper:` injection pattern).
    class Builder
      YIELD_STRIDE = 128
      BUDGET_COLUMNS = { "quest.web_call_budget" => :web_call_budget,
                         "quest.token_budget" => :token_budget,
                         "quest.spend_budget_usd" => :spend_budget_usd }.freeze
      REMEDIATE_MAX_ROUNDS_DEFAULT = 4
      DRAIN_ROUNDS_DEFAULT = 3
      STALL_WINDOW_DEFAULT = 1200

      # The default yielder (R2, Ruby quest K18/K35/K19): the reactor-brokered
      # INSTANCE yield under a task — `Async::Task.current?` is nil outside a reactor,
      # where the instance yield would RAISE, so the default is a no-op there. The
      # deprecated class form of the task yield is refused by name by the lint
      # gate (test/routing/routing_lint_test.rb is its Ruby twin).
      def self.default_yielder
        return -> {} unless defined?(::Async::Task) && ::Async::Task.current?

        -> { ::Async::Task.current.yield }
      end

      def initialize(conn:, yielder: nil)
        @conn = conn
        @yielder = yielder || self.class.default_yielder
        @walked = 0
      end

      # quest: the quests row (Hash) or an id; phase: the boundary phase row (Hash) or nil.
      def call(quest:, phase: nil, event: "phase_complete", session_id: nil, watcher: nil, now: nil)
        quest = @conn[:quests].where(id: quest).first if quest.is_a?(String) || quest.is_a?(Integer)
        raise Kquest::Engine::Error, "Routing::State.build: quest not found" unless quest

        @quest = quest
        @phase = phase
        @session_id = session_id
        @watcher = watcher
        @now = now || Time.now
        @user_id = quest.fetch(:user_id)
        @quest_id = quest.fetch(:id)
        @process = quest.fetch(:process_config) || {}
        @engine = Kquest::Engine.config(@conn)
        @tools = Kquest::Tools.config(@conn)
        @stop_rows = StopRules.rows # I68: the retired stop_rules table's rows, as code
        @snapshot = Kquest::Queries::StatusSnapshot.new(conn: @conn).status_fields(user_id: @user_id, quest_id: @quest_id)
        fields = {}
        Identifiers::INVENTORY.each { |name, f| fields[f.member] = resolve(name) }
        # stop_rules is a NAMED member carrying the frozen TUPLE (an Array — a
        # double-splat here is a TypeError; the reference's line crashed every
        # build — F-REF-4, found by the field-by-field proof).
        State.new(**fields, **context(phase, event), **carriers, **picks,
                  stop_rules: stop_rules)
      end

      private

      # ── the identifier resolutions (one per inventory name) ────────────
      def resolve(name)
        case name
        when "bare_claims" then @snapshot[:bare_claims]
        when "unreferenced" then @snapshot[:unreferenced]
        when "dual_arm_claims" then @snapshot[:dual_arm_claims]
        when "under_parented" then @snapshot[:under_parented]
        when "quest_theta" then @quest.fetch(:theta)
        when "quest_stop" then @quest.fetch(:stop)
        when "agenda_staged" then agenda_staged?
        when "resumes_kind" then resumes_kind
        when "v_remediate_streak" then remediate_streak
        when "v_settle_queue" then Kquest::Queries::SettleQueue.new(conn: @conn).count(quest_id: @quest_id)
        when "v_corroborate_queue" then Kquest::Queries::CorroborateQueue.new(conn: @conn).count(quest_id: @quest_id)
        when "v_explore_queue" then Kquest::Queries::ExploreQueue.new(conn: @conn).count(quest_id: @quest_id)
        when "v_survey_queue" then Kquest::Queries::SurveyQueue.new(conn: @conn).count(quest_id: @quest_id)
        when "v_staged_proposals" then Kquest::Queries::StagedProposals.new(conn: @conn).count(quest_id: @quest_id)
        when "v_decompose_remaining" then @snapshot[:decompose_remaining]
        when "v_unbuilt_chapters" then Kquest::Queries::ChapterCoverage.new(conn: @conn).count(quest_id: @quest_id)
        when "v_frontier_open" then @snapshot[:frontier_open]
        when "v_frontier_mass" then @snapshot[:frontier_mass]
        when "fb_eligible" then fb_eligible?
        when "frontier_build_rounds_used" then @conn[:phases].where(quest_id: @quest_id, kind: "frontier-build").count
        when "drain_rounds_used" then @conn[:phases].where(quest_id: @quest_id, kind: "descent-drain").count
        when "mass_decay_sustained" then mass_decay_sustained?
        when "mass_decay_ratio" then mass_decay_ratio
        when "mass_decay_run" then mass_decay_run
        when "plateau_flat" then plateau_flat?
        when "plateau_range" then plateau_range
        when "plateau_window_size" then [10, completed_descent_masses.size / 2].max
        when "phases_launched" then @conn[:phases].where(quest_id: @quest_id).count
        when "phase_attempts" then @phase ? @phase.fetch(:attempt_no).to_i : 0
        when "web_calls_used"
          @conn[:tool_calls].where(quest_id: @quest_id, ok: true)
                            .where(Sequel[:tool] => %w[web_search web_fetch agenda_stage]).count
        when "tokens_used"
          @conn[:usage_events].where(quest_id: @quest_id)
                              .sum(Sequel.lit("input_tokens + output_tokens + cache_read_tokens + cache_write_tokens")) || 0
        when "spend_used_usd" then @conn[:usage_events].where(quest_id: @quest_id).sum(:cost_usd) || BigDecimal("0")
        when "phase_elapsed_s" then @phase&.fetch(:started_at) ? (@now - @phase.fetch(:started_at)).to_i : 0
        when "session_inactivity_s" then session_inactivity_s
        when "context_window_fraction" then context_window_fraction
        when "transcript_growth"
          @watcher && @session_id ? @watcher.growth_for(@session_id, config_value("engine.slow_stall_window_s") || STALL_WINDOW_DEFAULT) : nil
        when "stall_window_s" then config_value("engine.slow_stall_window_s") || STALL_WINDOW_DEFAULT
        when "operator_absent"
          last = @conn[:quest_lifecycle_events].where(quest_id: @quest_id, actor: "operator")
                                              .order(Sequel.desc(:occurred_at)).first
          (@now - (last&.fetch(:occurred_at) || @quest.fetch(:created_at))).to_i
        when "v_sections_to_draft" then draftable[:count]
        when "section_loop_detour" then section_loop.detour ? 1 : 0
        when "section_review_scope" then section_review.scoped?
        when "section_review_verdict" then section_review.verdict
        when "section_review_stale" then section_review_stale?
        when "section_review_level" then section_review.level
        when "v_section_defect_rounds"
          section_review.scoped? ? section_drafts.review_rounds(@quest_id, section_review.section) : 0
        # I70 `console-compose` D4: the guards dig the totals from the ONE
        # memoized `sections_owed` payload — three full `SectionDrafts#call`
        # runs per build become ONE (the payload already carries both).
        when "v_sections_to_review" then sections_owed.dig(:totals, :to_review) || 0
        when "v_sections_to_revise" then sections_owed.dig(:totals, :to_revise) || 0
        when "quest.section_review_max_rounds" then section_review_max_rounds
        # The landed code fallbacks (GuardValues#resolve — the ruled caps survive an
        # unseeded database and the suite's config teardowns): I01 DR-32's 4 and the
        # descent-drain law's 3. Without them the field reads nil where GuardValues
        # reads the cap — an equivalence defect the wiring test pins.
        when "quest.remediate_max_rounds" then config_value(name) || REMEDIATE_MAX_ROUNDS_DEFAULT
        when "descent.drain_rounds_max" then config_value(name) || DRAIN_ROUNDS_DEFAULT
        when "v_chapters_to_assemble" then chapters_to_assemble.size
        when "v_report_to_assemble" then report_owed? ? 1 : 0
        when "v_level_defect_rounds" then level_defect_rounds
        when "v_stale_standing" then stale_standing? ? 1 : 0
        when "v_bound_version" then Kquest::Queries::StandingVersion.new(conn: @conn).bound?(quest_id: @quest_id) ? 1 : 0
        when "citation_coverage" then citation_coverage?
        when "verification_clean" then verification_clean?
        else config_value(name)
        end
      end

      # The landed config precedence (GuardValues#resolved_config_value + #config_value):
      # process override → the live quest budget COLUMN → the stop-rule default → engine/tools.
      def config_value(key)
        value = resolved_config_value(key)
        # 0 = OFF for the three budget lines, applied AFTER resolution to whichever
        # source the value came from (the landed arm, phase_runner.rb:2623): an accepted
        # 0 budget is NO CAP — left as a 0 threshold it would fire on the first token
        # or cent (`tokens_used > 0`); as nil the line cannot cross and the transition
        # guards' RHS resolves nil too.
        return nil if value && BUDGET_COLUMNS.key?(key) && value.zero?

        value
      end

      def resolved_config_value(key)
        return BigDecimal(@process.fetch(key).to_s) if @process.key?(key)

        column = BUDGET_COLUMNS[key]
        return BigDecimal(@quest.fetch(column).to_s) if column

        if (row = @stop_rows.find { |r| r.fetch(:config_key) == key })
          return row.fetch(:default)
        end

        line = @engine[key] || @tools[key]
        line && BigDecimal((line.is_a?(Hash) ? line.fetch(:value) : line).to_s)
      end

      def section_review_max_rounds
        raw = config_value("quest.section_review_max_rounds")
        n = raw&.to_i
        n && n >= 1 ? n : Kquest::Queries::SectionDrafts::SECTION_REVIEW_MAX_ROUNDS_DEFAULT
      rescue ArgumentError, TypeError
        Kquest::Queries::SectionDrafts::SECTION_REVIEW_MAX_ROUNDS_DEFAULT
      end

      def agenda_staged?
        @conn[:quest_sources].join(:sources, Sequel[:sources][:id] => Sequel[:quest_sources][:source_id])
                             .where(Sequel[:quest_sources][:quest_id] => @quest_id,
                                    Sequel[:sources][:user_id] => @user_id,
                                    Sequel[:sources][:role] => "agenda").count.positive?
      end

      def resumes_kind
        return nil unless @phase

        kind = @phase.fetch(:kind)
        return kind unless kind == "remediate"

        text = phase_result_text(@phase)
        text && JSON.parse(text)["resumes_kind"]
      rescue JSON::ParserError
        nil
      end

      def remediate_streak
        @conn[:phases].where(quest_id: @quest_id).order(Sequel.desc(:created_at), Sequel.desc(:round_no))
                      .select_map(:kind).take_while { |kind| kind == "remediate" }.size
      end

      def fb_eligible?
        mass = @snapshot[:frontier_mass]
        floor = config_value("quest.frontier_floor_mass")
        max = config_value("quest.frontier_build_max")
        floor.nil? || floor.zero? ||
          (mass < floor && resolve("frontier_build_rounds_used") < max)
      end

      def completed_descent_masses
        @completed_descent_masses ||= @conn[:phases].where(quest_id: @quest_id, kind: "descent", state: "complete")
                                                  .order(:created_at).select_map(:frontier_mass).compact
      end

      def mass_decay_sustained?
        window = config_value("descent.mass_decay_window") || 10
        runs = completed_descent_masses.last(window)
        return false if runs.size < window || runs.empty?

        cut = config_value("descent.mass_decay_cut_fraction") || BigDecimal("0.25")
        peak = [completed_descent_masses.max, 1].max
        runs.all? { |m| BigDecimal(m.to_s) <= cut * BigDecimal(peak.to_s) }
      end

      def mass_decay_ratio
        peak = completed_descent_masses.max
        return nil if peak.nil? || peak.zero?

        BigDecimal((completed_descent_masses.last || 0).to_s) / BigDecimal(peak.to_s)
      end

      def mass_decay_run
        cut = config_value("descent.mass_decay_cut_fraction") || BigDecimal("0.25")
        peak = [completed_descent_masses.max || 0, 1].max
        completed_descent_masses.reverse.take_while { |m| BigDecimal(m.to_s) <= cut * BigDecimal(peak.to_s) }.size
      end

      def plateau_range
        size = resolve("plateau_window_size")
        samples = @conn[:phases].where(quest_id: @quest_id, kind: "descent", state: "complete")
                                .exclude(frontier_open: nil).order(Sequel.desc(:created_at)).limit(size)
                                .select_map(:frontier_open)
        return nil if samples.size < size

        samples.max - samples.min
      end

      def plateau_flat?
        range = plateau_range
        range && range <= (config_value("descent.plateau_range_max") || 2) ? true : false
      end

      def session_inactivity_s
        return 0 unless @session_id

        last = @conn[:tool_calls].where(session_id: @session_id).max(:created_at) ||
               @conn[:sessions].where(id: @session_id).get(:started_at)
        last ? (@now - last).to_i : 0
      end

      def context_window_fraction
        return nil unless @session_id

        session = @conn[:sessions].where(id: @session_id).first
        return nil unless session && session[:context_tokens_peak]

        provider = @conn[:llm_providers].where(model_id: session[:model]).first
        return nil unless provider

        cw = provider[:context_window]
        mt = provider[:max_tokens]
        window = cw - (mt && mt < cw ? mt : 0)
        return nil unless window.positive?

        session[:context_tokens_peak].to_f / window
      end

      # ── the carriers (typed — never the raw jsonb) ─────────────────────
      def phase_result_text(phase) = phase && @conn[:phases].where(id: phase.fetch(:id)).get(Sequel.lit("result::text"))

      def phase_state(key)
        text = phase_result_text(@phase)
        return {} unless text

        st = JSON.parse(text)[key]
        # a non-Hash carrier reads as no state, as the landed reads it
        # (phase_runner.rb:3249's is_a?(Hash) on section_loop, :1240 on section_review)
        st.is_a?(Hash) ? st : {}
      rescue JSON::ParserError
        {}
      end

      def section_review
        @section_review ||= begin
          st = phase_state("section_review")
          SectionReviewCarrier.new(
            section: st["section"], draft_row_id: st["draft_row_id"], draft_revision: st["draft_revision"],
            verdict: st["verdict"], verdict_section: st["verdict_section"], level: st["level"],
            chapter: st["chapter"], return_to: st["return_to"],
            entered_from_phase_id: st["entered_from_phase_id"]
          )
        end
      end

      def section_loop
        @section_loop ||= begin
          st = phase_state("section_loop")
          detour = st["detour"] == true && st["resume"].is_a?(Hash)
          SectionLoopCarrier.new(
            detour: detour, resume_phase_id: detour && st["resume"]["phase_id"],
            resume_kind: detour && st["resume"]["kind"], return_to: st["return_to"], rule_id: st["rule_id"],
            returned_from_phase_id: st.dig("returned_from", "phase_id")
          )
        end
      end

      def section_review_stale?
        return false unless section_review.scoped? && section_review.draft_row_id
        # the landed guard (phase_runner.rb:2989): a non-String section is never stale
        return false unless section_review.section.is_a?(String)

        row = @conn[:section_drafts].where(id: section_review.draft_row_id).first
        row && row[:revision] != section_review.draft_revision ? true : false
      end

      def verification_clean?
        return false unless @phase

        text = phase_result_text(@phase)
        return false unless text

        text && JSON.parse(text).fetch("verification", {}).fetch("clean", false) == true
      rescue JSON::ParserError
        false
      end

      def citation_coverage?
        standing = @conn[:report_versions].where(quest_id: @quest_id, standing: true)
                                          .order(Sequel.desc(:version_seq)).first
        return false unless standing&.fetch(:bound_at)

        index = Kquest::Queries::ReportBinding.new(conn: @conn).citation_index(user_id: @user_id, quest_id: @quest_id)
                                              .map { |row| row.fetch(:id) }
        @conn[:report_citations].where(report_version_id: standing.fetch(:id)).all
            .all? { |c| c.fetch(:imported) || index.include?(c.fetch(:source_id)) }
      end

      # ── the ladder (I65 §S3 — the landed chapters_to_assemble / report_owed?) ──
      def section_drafts = @section_drafts ||= Kquest::Queries::SectionDrafts.new(conn: @conn)

      def sections_owed = @sections_owed ||= section_drafts.call(quest_id: @quest_id, user_id: @user_id)

      def level_phases
        @level_phases ||= @conn[:phases].where(quest_id: @quest_id, kind: "verification").order(:id)
                                        .select(Sequel.lit("id, result::text AS result_text")).to_a.filter_map do |r|
          next unless r[:result_text]

          state = JSON.parse(r[:result_text])["section_review"]
          next unless state.is_a?(Hash) && state["level"].is_a?(String) && !state["level"].empty?

          {id: r[:id], state: state}
        end
      rescue JSON::ParserError
        []
      end

      def accepted_question_cells
        sections_owed[:sections].select { |c| c[:kind] == "question" && c[:state] == "accepted" && c[:row_id] }
      end

      def chapter_address_of(cell) = cell[:address].split(".")[0...-1].join(".")

      def chapter_stamps
        @chapter_stamps ||= begin
          stamps = {}
          rows = @conn[:phases].where(quest_id: @quest_id, kind: "verification").order(Sequel.desc(:id))
                               .select(Sequel.lit("id, result::text AS result_text")).to_a.filter_map do |r|
            next unless r[:result_text]

            st = JSON.parse(r[:result_text])["section_review"]
            next unless st.is_a?(Hash)

            [r[:id], st]
          end
          accepted_question_cells.each do |c|
            addr = c.fetch(:address)
            accept_id = rows.find do |rid, st|
              verdicts = st["verdicts"].is_a?(Hash) ? st["verdicts"] : {}
              on_addr = verdicts[addr] || (st["verdict"] if st["verdict_section"] == addr)
              on_addr == "accept" && rid
            end&.first
            stamps[chapter_address_of(c)] = [stamps[chapter_address_of(c)], accept_id].compact.max
          end
          level_ids = level_phases.map { |r| r[:id] }
          unless level_ids.empty?
            @conn[:section_defects].join(:section_drafts, Sequel[:section_drafts][:id] => Sequel[:section_defects][:section_draft_id])
                                 .where(Sequel[:section_defects][:quest_id] => @quest_id)
                                 .where(Sequel[:section_defects][:raised_by_phase_id] => level_ids)
                                 .select(Sequel[:section_defects][:raised_by_phase_id], Sequel[:section_drafts][:section_question_id]).to_a.each do |row|
              cell = accepted_question_cells.find { |c| c[:question_id] == row[:section_question_id] }
              next unless cell

              ch = chapter_address_of(cell)
              stamps[ch] = [stamps[ch], row[:raised_by_phase_id]].compact.max
            end
          end
          stamps
        end
      rescue JSON::ParserError
        {}
      end

      # OWED, exactly (R7/D6) — the landed nil-stamp arm carried (I65 43a): a nil stamp owes.
      def chapters_to_assemble
        @chapters_to_assemble ||= begin
          by_chapter = accepted_question_cells.group_by { |c| chapter_address_of(c) }
          accept_ids = {}
          level_phases.each do |r|
            st = r[:state]
            next unless st["level"] == "chapter" && st["verdict"] == "accept" && st["chapter"].is_a?(String)

            accept_ids[st["chapter"]] = [accept_ids[st["chapter"]], r[:id]].compact.max
          end
          stamps = chapter_stamps
          by_chapter.keys.select { |addr| (n = accept_ids[addr]).nil? || stamps[addr].nil? || n < stamps[addr] }
        end
      end

      def report_owed?
        @report_owed ||= (accepted_question_cells.empty? ? false : report_owed_with_material?)
      end

      def report_owed_with_material?
        accepts = level_phases.select { |r| r[:state]["level"] == "report" && r[:state]["verdict"] == "accept" }
        return true if accepts.empty?

        latest_accept = accepts.max_by { |r| r[:id] }
        stamps = chapter_stamps
        report_stamp = [stamps.values.compact.max, level_phases.select { |r| r[:state]["level"] == "chapter" }.map { |r| r[:id] }.max].compact.max
        return true if report_stamp.nil? || report_stamp > latest_accept[:id]

        defects = level_phases.select { |r| r[:state]["level"] == "report" && r[:state]["verdict"] == "defects" }
        return false if defects.empty?

        level_report_service_complete?(defects.max_by { |r| r[:id] })
      end

      def level_report_service_complete?(round)
        named_ids = @conn[:section_defects].where(quest_id: @quest_id, raised_by_phase_id: round[:id])
                                           .select(:section_draft_id).to_a.map { |r| r[:section_draft_id] }.uniq
        named_ok = named_ids.all? { |id| (row = @conn[:section_drafts].where(id: id).first) && row[:accepted_at] }
        redraft_done = @conn[:phases].where(quest_id: @quest_id, kind: "synthesis", state: "complete")
                                     .where(Sequel[:id] > round[:id]).order(Sequel.desc(:id))
                                     .select(Sequel.lit("id, result::text AS result_text")).to_a.any? do |r|
          next unless r[:result_text]

          st = JSON.parse(r[:result_text])["section_review"]
          st.is_a?(Hash) && st["level_defects"].is_a?(Array) && !st["level_defects"].empty?
        end
        named_ok && redraft_done
      rescue JSON::ParserError
        false
      end

      def level_defect_rounds
        return 0 unless section_review.level?

        level = section_review.level
        chapter = section_review.chapter
        rounds = level_phases.select do |r|
          st = r[:state]
          st["level"] == level && (level != "chapter" || st["chapter"] == chapter)
        end
        count = 0
        rounds.reverse_each do |r|
          case r[:state]["verdict"]
          when "defects" then count += 1
          when "accept" then break
          end
        end
        count
      end

      def stale_standing?
        standing = @conn[:report_versions].where(quest_id: @quest_id, standing: true).order(Sequel.desc(:version_seq)).first
        Kquest::Queries::StaleStanding.new(conn: @conn).call(quest_id: @quest_id, standing: standing) ? true : false
      end

      def draftable
        @draftable ||= Kquest::Queries::DraftableSections.new(conn: @conn).call(quest_id: @quest_id, user_id: @user_id)
      end

      # ── the ACT's picks (the mint arms' choices — the landed ordered fallbacks) ──
      def pick_of(cell, row) = SectionPick.new(address: cell[:address], row_id: row[:id], revision: row[:revision])

      # The owed sections (D-T) — the landed partition: an open defect on the CURRENT revision
      # owes a REVISE, else a REVIEW.
      def owed_sections
        current = @conn[:section_defects].where(quest_id: @quest_id, resolved_at: nil)
                                          .select(:section_draft_id, :draft_revision).to_a.group_by { |r| r[:section_draft_id] }
        rows = @conn[:section_drafts].where(quest_id: @quest_id).to_a.to_h { |r| [r[:id], r] }
        sections_owed[:sections].filter_map do |cell|
          next unless cell[:deliverable] && cell[:state] != "accepted" && cell[:row_id]
          @walked += 1
          yield_if_due
          row = rows[cell[:row_id]]
          next unless row

          revise = current.fetch(cell[:row_id], []).any? { |d| d[:draft_revision] == row[:revision] }
          {cell: cell, row: row, owed: revise ? :revise : :review}
        end
      end

      def pending_scoped_addresses
        @conn[:phases].where(quest_id: @quest_id, state: "pending").select(Sequel.lit("result::text AS result_text")).to_a.filter_map do |r|
          next unless r[:result_text]

          JSON.parse(r[:result_text])["section_review"]["section"]
        rescue JSON::ParserError, TypeError, NoMethodError
          nil
        end
      end

      # The return's ORDERED fallback (phase_runner.rb#section_review_return_pick + #level_return_pick).
      def return_pick(owed)
        cap = section_review_max_rounds
        pending = pending_scoped_addresses
        revise = owed.find { |o| o[:owed] == :revise && !pending.include?(o[:cell][:address]) && section_drafts.review_rounds(@quest_id, o[:cell][:address]) < cap }
        return [:revise, pick_of(revise[:cell], revise[:row]), nil, nil] if revise

        escalate = owed.find { |o| o[:owed] == :revise && section_drafts.review_rounds(@quest_id, o[:cell][:address]) >= cap }
        return [:escalate, pick_of(escalate[:cell], escalate[:row]), nil, nil] if escalate
        return [:band, nil, nil, nil] if section_review.entered_from_phase_id.is_a?(String)

        pick = level_return_pick(owed)
        return [pick[:return_pick], nil, pick[:level], pick[:chapter]] if pick

        review = owed.find { |o| o[:owed] == :review }
        review ? [:review, pick_of(review[:cell], review[:row]), nil, nil] : [:quest_level, nil, nil, nil]
      end

      def level_return_pick(owed)
        latest = level_phases.select { |r| r[:state]["verdict"] == "defects" }.last
        if latest
          served = level_report_service_complete?(latest)
          redraft_done = @conn[:phases].where(quest_id: @quest_id, kind: "synthesis", state: "complete")
                                       .where(Sequel[:id] > latest[:id]).select(Sequel.lit("result::text AS result_text")).to_a.any? do |r|
            next unless r[:result_text]

            st = JSON.parse(r[:result_text])["section_review"]
            st.is_a?(Hash) && st["level_defects"].is_a?(Array) && !st["level_defects"].empty?
          end
          if redraft_done && served
            return {return_pick: :level, level: latest[:state]["level"], chapter: latest[:state]["chapter"]}
          end
          unless redraft_done
            list = latest[:state]["level_defects"].is_a?(Array) ? latest[:state]["level_defects"] : []
            return {return_pick: :redraft, level: latest[:state]["level"], chapter: latest[:state]["chapter"]} unless list.empty?
          end
        end
        if owed.empty? && resolve("v_sections_to_review").zero?
          chapters = chapters_to_assemble
          return {return_pick: :level, level: "chapter", chapter: chapters.first} unless chapters.empty?
          return {return_pick: :level, level: "report", chapter: nil} if report_owed?
        end
        nil
      end

      def yield_if_due
        return unless (@walked % YIELD_STRIDE).zero?

        @yielder.call
      end

      # ── the stop rules as read (the sweep's inputs, in rule order) ──────
      def rule_mode(row)
        key = row.fetch(:config_key)
        if key.start_with?("engine.")
          (@engine[key] || {}).fetch(:mode, "advisory")
        else
          default = BUDGET_COLUMNS.key?(key) ? "hard" : "advisory"
          (@process.fetch("modes", {}) || {})[key] || default
        end
      end

      def stop_rules
        @stop_rows.map do |row|
          key = row.fetch(:config_key)
          StopRule.new(rule_id: row.fetch(:rule_id), config_key: key, operator: row.fetch(:operator),
                       value: resolve(Identifiers::STOP_RULE_METRICS.fetch(row.fetch(:rule_id))),
                       threshold: config_value(key), mode: rule_mode(row), metric: row.fetch(:metric))
        end
      end

      def context(phase, event)
        {event: event, phase_kind: phase && phase.fetch(:kind), phase_id: phase && phase.fetch(:id),
         phase_round_no: phase && phase.fetch(:round_no), quest_id: @quest_id}
      end

      def carriers
        # @phase may be nil (a briefing-init boundary) — the scope hash only
        # exists when a boundary phase carries the carrier (the wiring test's
        # phase-less arm pins this; the reference crashed here — F-REF-4).
        sc = @phase ? (phase_state("section_review")["resumes_scope"] || {}) : {}
        @carriers ||= {section_review: section_review, section_loop: section_loop,
                       resumes_scope_section: sc["section"].is_a?(String) ? sc["section"] : nil}
      end

      def picks
        @picks ||= begin
          owed = owed_sections
          @walked += draftable[:sections].size
          yield_if_due
          pick, cell, level, chapter = return_pick(owed)
          first = ->(kind) { (o = owed.find { |x| x[:owed] == kind }) && pick_of(o[:cell], o[:row]) }
          d = draftable[:sections].first
          {draftable_first: d && SectionPick.new(address: d[:address], row_id: nil, revision: nil),
           first_owed_review: first.call(:review), first_owed_revise: first.call(:revise),
           return_pick: pick, return_pick_section: cell, return_pick_level: level, return_pick_chapter: chapter,
           chapters_to_assemble: chapters_to_assemble.freeze}
        end
      end
    end
  end
end
