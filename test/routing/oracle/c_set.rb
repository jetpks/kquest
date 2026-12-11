# frozen_string_literal: true

require_relative "../oracle_support"

module RoutingOracle
  # SET (c) — a SEEDED randomized sample biased to boundaries (Random.new(42); the seed is
  # printed so every mismatch is replayable). Budget 0 = OFF states are drawn the BUILDER'S
  # way (a nil budget field AND a nil SR-02/03/04 threshold — R7, never 0), and every
  # phase-ful state carries a phase id so the detour carrier's content is exercised, not
  # compared nil-to-nil.
  module SetC
    L = Kquest::Routing::Literals
    E = Kquest::Routing::Enumeration
    SEED = 42
    N = 100_000
    EVENTS = %w[budget_exhausted phase_cap graph_invalid transcript_ceiling
                slow_stall_unattended retry_cap_exhausted verification_failed].freeze
    BUDGET_MEMBERS = %i[quest_web_call_budget quest_token_budget quest_spend_budget_usd].freeze

    module_function

    def run(rows:, runner:, n: N, seed: SEED, print: true)
      rng = Random.new(seed)
      stats = {cells: 0, mm_count: 0, samples: [], raises: 0, wrong_raises: 0}
      t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      n.times do |i|
        state = random_state(rng, i)
        stats[:cells] += 1
        decision = Kquest::Routing.decide(state)
        old = begin
          RoutingOracle.old_signature(rows, runner, state)
        rescue Kquest::Engine::Error => e
          raise unless e.message.include?("unresolvable")

          stats[:raises] += 1
          new = RoutingOracle.new_signature(decision)
          stats[:wrong_raises] += 1 unless RoutingOracle.raise_ok_tuple?(new)
          :raises
        end
        next if old == :raises

        new = RoutingOracle.new_signature(decision)
        next if new == old

        stats[:mm_count] += 1
        if stats[:samples].size < 25
          stats[:samples] << "ORACLE[c] ##{i} #{RoutingOracle.cell_name(state.event, state, nil)}\n" \
                             "      old=#{old.inspect}\n      new=#{new.inspect}"
        end
      end
      seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
      if print
        $stdout.puts format("ORACLE[c] seed=%d cells=%d mismatches=%d landed_raises=%d wrong_unresolvable=%d seconds=%.2f",
                            seed, stats[:cells], stats[:mm_count], stats[:raises], stats[:wrong_raises], seconds)
        $stdout.flush
      end
      [stats[:cells], {count: stats[:mm_count], samples: stats[:samples]}, stats[:raises],
       stats[:wrong_raises], seconds]
    end

    def random_state(rng, i)
      from = Kquest::Routing::FROM_PHASES.sample(random: rng)
      event = rng.rand < 0.75 ? "phase_complete" : EVENTS.sample(random: rng)
      fields = {quest_theta: E::VOCAB.fetch(:quest_theta).sample(random: rng),
                quest_stop: E::VOCAB.fetch(:quest_stop).sample(random: rng)}
      Kquest::Routing::Identifiers::INVENTORY.each_value do |f|
        fields[f.member] = random_field(f, rng)
      end
      fields[:phases_launched] = [199, 200, 201, 5].sample(random: rng) if i.even?
      # the 0 = OFF arm, R7 — and the arm's OTHER face: a literal 0 budget field is a value
      # the builder never produces (a 0 column resolves to a NIL field), so 0 collapses to nil
      BUDGET_MEMBERS.each { |m| fields[m] = nil if rng.rand < 0.05 || fields[m].to_f.zero? }
      fields = RoutingOracle.resolve_fields(fields) # the four default-keyed config fields
      pick = PICKS.sample(random: rng)
      review = Kquest::Routing::SectionReviewCarrier.new(
        section: [nil, "1.1", "1.1"].sample(random: rng), draft_row_id: "d-1", draft_revision: [1, 2].sample(random: rng),
        verdict: VERDICTS.sample(random: rng), verdict_section: nil,
        level: LEVELS.sample(random: rng), chapter: CHAPTERS.sample(random: rng),
        return_to: RETURN_TOS.sample(random: rng), entered_from_phase_id: ENTERED_FROM.sample(random: rng))
      loop = Kquest::Routing::SectionLoopCarrier.new(
        detour: DETOURS.sample(random: rng), resume_phase_id: "p-9", resume_kind: "decompose",
        return_to: "decompose", rule_id: "SR-04", returned_from_phase_id: nil)
      rules = RoutingOracle.stop_rules_for(fields)
      rules = rules.map { |r| BUDGETS.include?(r.rule_id) && rng.rand < 0.3 ? r.with(mode: "advisory") : r }.freeze
      L.base_state(**fields, phase_kind: from == "briefing-init" ? nil : from,
                   phase_id: from == "briefing-init" ? nil : "p-#{i % 7}", event: event,
                   section_review: review, section_loop: loop, draftable_first: pick,
                   first_owed_review: pick, first_owed_revise: pick,
                   return_pick: RETURN_PICKS.sample(random: rng),
                   return_pick_section: pick, return_pick_level: %w[chapter report].sample(random: rng),
                   return_pick_chapter: CHAPTERS.sample(random: rng),
                   chapters_to_assemble: CHAPTER_SETS.sample(random: rng).freeze, stop_rules: rules)
    end

    BUDGETS = %w[SR-02 SR-03 SR-04].freeze

    # the sample domains as CONSTANTS — an array literal re-allocates on every call and the
    # generator runs 64 fields × 100,000 cells (R19(ii)'s measured overhead, kept lean)
    INT_DOMAIN = [0, 0, 0, 1, 1, 2, 3, 4, 9, 10, 11, 99, 100, 101, 199, 200, 201, 3599, 3600, 3601].freeze
    NUM_DOMAIN = [0, 0.25, 0.5, 0.9, 0.99, 1, 1.0, 1.01, 2, 3, 4, 10, 100, 101, 200, 201, 3600, 3601].freeze
    PICKS = [nil, Kquest::Routing::SectionPick.new(address: "1.1", row_id: "d-1", revision: 1)].freeze
    VERDICTS = [nil, "accept", "defects"].freeze
    LEVELS = [nil, nil, "chapter", "report"].freeze
    CHAPTERS = [nil, "1"].freeze
    RETURN_TOS = [nil, "decompose"].freeze
    ENTERED_FROM = [nil, nil, "p-7"].freeze
    DETOURS = [false, false, false, true].freeze
    RETURN_PICKS = %i[revise escalate band level redraft review quest_level].freeze
    CHAPTER_SETS = [[], ["1"], %w[1 2]].freeze

    def random_field(f, rng)
      case f.kind
      when :boolean then rng.rand < 0.5
      when :integer then INT_DOMAIN.sample(random: rng)
      when :number then f.nilable && rng.rand < 0.15 ? nil : NUM_DOMAIN.sample(random: rng)
      when :string then f.nilable && rng.rand < 0.2 ? nil : Kquest::Routing::Enumeration::VOCAB.fetch(f.member, [""]).sample(random: rng)
      end
    end
  end
end
