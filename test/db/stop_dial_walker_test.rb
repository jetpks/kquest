# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require "digest"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/identity_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/engine/session_supervisor"

# THE WALKER (I56 `stop-dial-conformance`; Spec §S3, AC1 — THE SPINE). The
# REAL `PhaseRunner#evaluate_boundary` over the REAL seeded `phase_transitions`
# rows — every band `from ∈ {settle, corroborate, explore, survey}` × the 16
# atom shapes × both stops × every θ read from `Kquest::Queries::Theta::THETAS`
# (the list is read, never typed), each evaluation inside a rolled-back
# savepoint, the dial written INSIDE the savepoint before each evaluation so
# every θ sees the same plant (§S3.1). A grep is forbidden by the operator's
# ruling; a values-injected evaluator would prove the guards, not the routes —
# the walker walks the first-match table the way the boundary itself does.
#
# §S3.3 (the single-step law) is asserted at every step of every walk from the
# READ values (the queues through the real `GuardValues`, never recomputed
# from the plants); §S3.4 (the trace) follows continuations under ONE stated
# abstraction — a repeat removes the atoms feeding that queue, a hand-off or
# promotion plants a complete phase of `to` — and the terminus (verdict, exit
# label, marker rule_id) never differs by θ. The budget arm (§S3.5) crosses
# each of the four budgets from every work kind; the staged slice proves the
# staged-wait and D1's "a staged row blocks a terminus, never work"; §S3.6
# carries the two secondary assertions. Measured cell/call counts and the
# file's wall time are printed for the builder's report.
class StopDialWalkerTest < Minitest::Test
  BANDS = {"settle" => "v_settle_queue", "corroborate" => "v_corroborate_queue",
           "explore" => "v_explore_queue", "survey" => "v_survey_queue"}.freeze
  ATOMS = %w[FU FT UU L].freeze
  SHAPES = (0...(1 << ATOMS.size)).map do |bits|
    ATOMS.each_with_index.select { |_a, i| bits & (1 << i) != 0 }.map(&:first)
  end.freeze
  THETAS = Kquest::Queries::Theta::THETAS
  STOPS = %w[scope-complete churn].freeze
  # I57's build dimension for the decompose `from` (§S3.2): `clean` — no
  # unmined source, chapter 1 declared built when no atom builds it; `full` —
  # a second active chapter with none of the four coverage signals and one
  # staged citable source with no evidence row.
  BUILDS = %w[clean full].freeze
  # The trace subset that runs the FULL decompose walk (owed → the band → the
  # build → the terminus); the rest of the sweep asserts the first step.
  TRACE_SHAPES = [%w[FU], %w[L], %w[UU], %w[FU UU]].freeze
  BUDGET_BUDGETS = %w[web tokens spend phases].freeze
  BUDGET_FROMS = %w[settle corroborate explore survey decompose].freeze
  # The shadowed block (base `280d3df` ordinals 42–45 → live ordinals 53–56;
  # I66 continuous-acceptance §G6 re-aim: the seven section-loop rows join and
  # R7's deletion absorbs one → live ordinals 57–60): the walker proves it
  # unreachable by never matching it in any cell (§S3.6b).
  SHADOWED_ORDINALS = (57..60).freeze
  MAX_STEPS = 10

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @stderr = StringIO.new
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      publisher: nil, stderr: @stderr
    )
    @user_ids = []
    @cells = 0
    @matched_ordinals = []
    @t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def teardown
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - @t0
    puts format("WALKER[%s]: %d cells, %.2f s", name, @cells, elapsed)
    @user_ids.each { |uid| OrchestratorFixtures.cleanup(conn, user_id: uid) }
  end

  # ── the plant rig (§S3.2 — the landed harness's own plants) ───────────

  # `build:` is I57's decompose dimension (§S3.2): `:clean` declares chapter 1
  # built when no atom builds it and stages nothing; `:full` adds a second
  # active chapter with none of the four coverage signals and one staged
  # citable source with no evidence row. The dimension reads through the real
  # GuardValues (asserted once per plant by the sweeps).
  def mint_walker_quest(from, shape, build: :none)
    user_id = conn[:users].insert(handle: "gh-#{SecureRandom.hex(6)}",
                                  github_uid: SecureRandom.uuid,
                                  username: "w#{SecureRandom.hex(6)}",
                                  name: "Walker fixture", created_at: Time.now)
    @user_ids << user_id
    quest_id = conn[:quests].insert(
      user_id: user_id, topic: "walker #{from} #{shape.join('+')} #{build}", state: "active",
      handle: IdentityFixtures.handle(:quest), web_call_budget: 16, token_budget: 1_000_000,
      spend_budget_usd: BigDecimal("1.0"),
      process_config: Sequel.lit("'{}'::jsonb"), model_config: Sequel.lit("'{}'::jsonb")
    )
    spawner = conn[:phases].insert(user_id: user_id, quest_id: quest_id, kind: from == "decompose" ? "frontier-build" : "decompose",
                                   round_no: 1, attempt_no: 1, state: "complete",
                                   started_at: Time.now - 900, ended_at: Time.now - 800,
                                   created_at: Time.now - 900)
    boundary = conn[:phases].insert(user_id: user_id, quest_id: quest_id, kind: from,
                                    round_no: 1, attempt_no: 1, state: "complete",
                                    started_at: Time.now - 600, ended_at: Time.now - 500,
                                    created_at: Time.now - 600)
    chapter_id = conn[:chapters].insert(user_id: user_id, quest_id: quest_id, position: 1,
                                        title: "the walked chapter", state: "active",
                                        source: "walker")
    atoms = {}
    atoms["FU"] = need(user_id, quest_id, spawner, chapter_id, filed: true) if shape.include?("FU")
    atoms["FT"] = need(user_id, quest_id, spawner, chapter_id, filed: true, touched: true) if shape.include?("FT")
    atoms["UU"] = need(user_id, quest_id, spawner, nil, filed: false) if shape.include?("UU")
    atoms["L"] = line(user_id, quest_id, chapter_id) if shape.include?("L")
    if build == :clean && atoms.values_at("FU", "FT", "L").compact.empty?
      # no atom builds chapter 1 ({} and UU leave it signal-free): the clean
      # dimension DECLARES it built, so the decompose boundary reads
      # v_unbuilt_chapters = 0.
      conn[:chapter_builds].insert(user_id: user_id, quest_id: quest_id,
                                   chapter_id: chapter_id, phase_id: spawner,
                                   note: "the walker's clean build")
    end
    if build == :full
      conn[:chapters].insert(user_id: user_id, quest_id: quest_id, position: 2,
                             title: "the walker's second chapter", state: "active",
                             source: "walker")
      OrchestratorFixtures.mint_source(conn, user_id: user_id, quest_id: quest_id,
                                       snapshot: "the walker's unmined build bytes")
    end
    [user_id, quest_id, boundary, atoms]
  end

  def need(user_id, quest_id, spawner, chapter_id, filed:, touched: false)
    seq = conn[:claims].where(quest_id: quest_id).max(:quest_seq).to_i + 1
    cid = conn[:claims].insert(user_id: user_id, quest_id: quest_id, quest_seq: seq,
                               text: "walker claim ##{seq}",
                               urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10])
    id = conn[:frontier_entries].insert(
      user_id: user_id, quest_id: quest_id, claim_id: cid,
      need: "walker need ##{cid[-8..]}", uncertainty: 3, relevance: 3,
      state: "open", spawned_by_phase_id: spawner,
      chapter_id: chapter_id, chapter_set_by: chapter_id ? "operator" : nil,
      chapter_reason: chapter_id ? "filed by the walker" : nil,
      opened_at: Time.now - 500
    )
    if touched
      # a LATER session's write tool names the claim (explore_survey_queue_test's
      # `call` shape) — the question is WORKED, so explore/survey drop it while
      # settle and corroborate still owe it.
      session_id = conn[:sessions].insert(user_id: user_id, quest_id: quest_id,
                                          phase_id: conn[:phases].where(quest_id: quest_id)
                                                                   .order(Sequel.desc(:created_at)).first[:id],
                                          mode: "autonomous", driver: "orchestrator",
                                          model: "m", started_at: Time.now - 100)
      conn[:tool_calls].insert(user_id: user_id, quest_id: quest_id, session_id: session_id,
                               seq: 1, tool: "claim_set",
                               args: Sequel.lit("?::jsonb", JSON.generate("node" => "K#{seq}")),
                               result: Sequel.lit("'{}'::jsonb"), ok: true,
                               created_at: Time.now - 100)
    end
    # I57 §S3.1/D7 — THE ZEROS CONSTRAINT: `decompose` is not zeros-exempt, so
    # every planted claim is anchored (an evidence edge — `unreferenced` is
    # evidence_count = 0) and never bare after the trace closes its question
    # (a typed terminal: closing the entry drops the open-frontier arm of
    # `bare`). One shared source per quest anchors them all; the four queue
    # readers read NO claim terminal or evidence, so the vectors do not move
    # (asserted: still 16 distinct per band).
    # (sources carries no quest_id — the quest link is quest_sources — so the
    # shared anchor is looked up through the membership table. The anchor
    # snapshot is long enough to carry every claim's evidence RANGE: the
    # evidence table's uq_evidence_quest_range refuses a duplicate
    # (quest, source, byte_start, byte_end), so each anchor takes the next
    # 8-byte slot.)
    anchor_row = conn[:quest_sources].where(quest_id: quest_id).first
    if anchor_row
      anchor_id = anchor_row[:source_id]
      anchor_size = conn[:sources].where(id: anchor_id).get(:snapshot_byte_count)
    else
      snapshot = "walker anchor bytes".ljust(256, ".")
      anchor_id = OrchestratorFixtures.mint_source(conn, user_id: user_id, quest_id: quest_id,
                                                   snapshot: snapshot).fetch(:id)
      anchor_size = snapshot.bytesize
    end
    offset = conn[:evidence].where(quest_id: quest_id, source_id: anchor_id).count * 8
    evidence_id = conn[:evidence].insert(user_id: user_id, quest_id: quest_id,
                                         source_id: anchor_id, reading: "the plant's anchor",
                                         byte_start: offset, byte_end: offset + 7,
                                         snapshot_byte_count: anchor_size)
    conn[:evidence_edges].insert(user_id: user_id, quest_id: quest_id, evidence_id: evidence_id,
                                 relation: "supports", claim_id: cid, position: 1)
    conn[:claims].where(id: cid).update(terminal_type: "primary-empirical",
                                        terminal_basis: "walker-plant")
    {entry: id, claim: cid}
  end

  # The owed corroborate line (corroborate_phase_test's `plant_line` shape):
  # an accumulation claim under the active chapter, derived from two
  # terminal, anchored parents whose sources form ONE independence channel —
  # the second source DERIVES-FROM the first. Two independent sources would
  # be two channels and the line would not be owed (the depth queue's
  # `distinct_lines` arm), and a missing derivation row leaves the root an
  # OPEN claim under the chapter — settle's side feeds it and the lattice
  # collapses to FT's vector.
  def line(user_id, quest_id, chapter_id)
    seq = conn[:claims].where(quest_id: quest_id).max(:quest_seq).to_i + 1
    root = conn[:claims].insert(user_id: user_id, quest_id: quest_id, quest_seq: seq,
                                text: "walker line parent ##{seq}",
                                urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10])
    derivations = []
    first_source = nil
    2.times do |i|
      snapshot = "walker snapshot bytes #{i} — padded past the second evidence range"
      pseq = conn[:claims].where(quest_id: quest_id).max(:quest_seq).to_i + 1
      parent = conn[:claims].insert(user_id: user_id, quest_id: quest_id, quest_seq: pseq,
                                    text: "walker terminal parent ##{pseq}",
                                    urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10],
                                    terminal_type: "primary-empirical", terminal_basis: "walker")
      source = OrchestratorFixtures.mint_source(conn, user_id: user_id, quest_id: quest_id,
                                                snapshot: snapshot)
      if i.zero?
        first_source = source.fetch(:id)
      else
        conn[:sources].where(id: source.fetch(:id))
                      .update(independence_kind: "derives-from",
                              independence_of: first_source,
                              independence_set_by: "model")
      end
      evidence_id = conn[:evidence].insert(user_id: user_id, quest_id: quest_id,
                                           source_id: source.fetch(:id), reading: "a reading",
                                           byte_start: i * 16, byte_end: i * 16 + 8,
                                           snapshot_byte_count: snapshot.bytesize)
      conn[:evidence_edges].insert(user_id: user_id, quest_id: quest_id, evidence_id: evidence_id,
                                   relation: "supports", claim_id: parent, position: 1)
      derivations << conn[:claim_derivations].insert(user_id: user_id, quest_id: quest_id,
                                                     claim_id: root, parent_claim_id: parent,
                                                     position: i + 1, kind: "accumulation",
                                                     kind_set_by: "model")
    end
    conn[:chapter_claims].insert(user_id: user_id, quest_id: quest_id, chapter_id: chapter_id,
                                 claim_id: root, role: "supporting")
    # the owed line's root is ANCHORED too (I57 §S3.1/D7: it has derivations,
    # so it is never bare, but without an edge it would read unreferenced at
    # the decompose boundary the trace now passes through).
    anchor_row = conn[:quest_sources].where(quest_id: quest_id).first
    if anchor_row
      anchor_id = anchor_row[:source_id]
      anchor_size = conn[:sources].where(id: anchor_id).get(:snapshot_byte_count)
    else
      snapshot = "walker anchor bytes".ljust(256, ".")
      anchor_id = OrchestratorFixtures.mint_source(conn, user_id: user_id, quest_id: quest_id,
                                                   snapshot: snapshot).fetch(:id)
      anchor_size = snapshot.bytesize
    end
    offset = conn[:evidence].where(quest_id: quest_id, source_id: anchor_id).count * 8
    evidence_id = conn[:evidence].insert(user_id: user_id, quest_id: quest_id,
                                         source_id: anchor_id, reading: "the line's anchor",
                                         byte_start: offset, byte_end: offset + 7,
                                         snapshot_byte_count: anchor_size)
    conn[:evidence_edges].insert(user_id: user_id, quest_id: quest_id, evidence_id: evidence_id,
                                 relation: "supports", claim_id: root, position: 1)
    {claim: root, derivations: derivations}
  end

  # (the per-claim anchor helper is gone since I57: the plant anchors and
  # terminal-types every claim itself — §S3.1's zeros constraint is the
  # plant's own law now, not an arm's preamble.)

  # ── the reads (§S3.1 — through the REAL GuardValues) ──────────────────

  # The READ values, lazy: `own` always; the map only for a churn step; the
  # staged count only once own reads 0; the build counters (I57 §S3.3 rule 3b
  # and the decompose cascade) whenever own reads 0 or the step is deep; the
  # frontier residue only at the map-empty terminus (`deep:`). Every read
  # goes through the REAL GuardValues — never recomputed from the plants
  # (§S3.1) — it just reads only the value the rule cascade needs at that
  # step.
  # The READ values: `own` eager; everything else read THROUGH the same
  # GuardValues instance exactly when the rule cascade consults it —
  # `GuardValues#value` memoizes per name, so a D1 cell never pays for the
  # map, the staged count or the build counters (§S3.1: every read through
  # the REAL GuardValues — never recomputed from the plants).
  def read_values(quest_id, band, stop, config, deep: false)
    quest = conn[:quests].where(id: quest_id).first
    values = Kquest::Orchestrator::GuardValues.new(conn: conn, quest: quest, phase: nil,
                                                   config: config, session_id: nil, watcher: nil)
    # a decompose boundary carries no own queue — the cascade reads the three
    # bands, the map, the staged count and the build counters as it needs them
    own = band == "decompose" ? 0 : values.value(BANDS.fetch(band))
    {own: own, values: values}
  end

  def marker_of(phase_id)
    text = conn[:phases].where(id: phase_id).get(Sequel.lit("result::text"))
    stop = text && JSON.parse(text)["stop"]
    stop || {}
  rescue JSON::ParserError
    {}
  end

  def lifecycle_notes(quest_id)
    conn[:quest_lifecycle_events].where(quest_id: quest_id).select_map(:note)
  end

  # The law's own cascade (§S3.3) over the READ values. For a BAND boundary:
  # I56's rules 1–3, then I57's rule 3b (the build-return — a route, not a
  # stop), then I56's rules 4–6. For a DECOMPOSE boundary: the I57 cascade
  # (§S3.3b D1–D7). Both return [exit_kind, to_phase]; the step-1 preview
  # cross-checks the derivation against the real first-match table, and every
  # later step asserts the boundary's outcome against it. The preview's
  # MATCHED ROW is also the source of a CONTINUATION's exit label: decompose
  # → settle now has TWO rows (the θ hand-off and the θ-free owed row), so
  # no unique-(from, to) lookup can name the fired row any more.
  def derive_exit(band, stop, theta, reads, quest_id, config)
    values = reads[:values]
    # I66 continuous-acceptance §G6 (§S2.5, R0/R6): RULE 0 ahead of rule 1 —
    # the section loop yields BEFORE the repeat: a draftable section over a
    # clean graph (the three zeros met — the row's own guard) enters the loop.
    if values.value("v_sections_to_draft").positive? &&
       values.value("bare_claims").zero? && values.value("unreferenced").zero? &&
       values.value("dual_arm_claims").zero? && values.value("under_parented").zero?
      ["section-loop", "synthesis"]
    elsif reads[:own].positive?
      [continuation_exit(band, band), band] # the repeat — the ONE (band, band) row
    else
      target = Kquest::Queries::Theta.new(conn: conn).band(theta).fetch(:kind)
      target_queue = BANDS[target]
      if target != band && target_queue && values.value(target_queue).positive?
        ["theta-band-handoff", target]
      elsif stop == "churn" && values.value("v_survey_queue").positive?
        ["map-promote", "survey"]
      elsif values.value("v_unbuilt_chapters").positive? || values.value("v_decompose_remaining").positive?
        ["counter-exit", "decompose"] # rule 3b: the build-return
      elsif values.value("v_staged_proposals").positive?
        ["staged-wait", "paused"]
      elsif stop == "scope-complete"
        ["queue-drained-exit", "synthesis"]
      else
        ["map-empty-exit", "synthesis"]
      end
    end
  end

  # The DECOMPOSE cascade (I57 §S3.3b), derived from the READ values:
  # D1 θ's own band owed → that band; D2 the first owed band in the table's
  # order settle → corroborate → explore; D3 churn promotes a non-empty map;
  # D4 any build work loops; D5 staged rows pause; D6 scope-complete drains;
  # D7 churn's map-empty terminus. Returns [exit_kind, to_phase].
  def derive_decompose_exit(stop, theta, reads)
    values = reads[:values]
    target = Kquest::Queries::Theta.new(conn: conn).band(theta).fetch(:kind)
    owed = if values.value(BANDS.fetch(target)).positive?
             target # D1: θ's own band is the owed one entered first
           else
             %w[settle corroborate explore].find { |b| values.value(BANDS.fetch(b)).positive? }
           end
    if owed
      ["autonomy-handoff", owed]
    elsif stop == "churn" && values.value("v_survey_queue").positive?
      ["map-promote", "survey"] # D3
    elsif values.value("v_decompose_remaining").positive? || values.value("v_unbuilt_chapters").positive?
      ["counter-exit", "decompose"] # D4: the loop rows
    elsif values.value("v_staged_proposals").positive?
      ["staged-wait", "paused"] # D5
    elsif stop == "scope-complete"
      ["queue-drained-exit", "synthesis"] # D6 — over a non-empty map too (the map is unowed)
    else
      ["map-empty-exit", "synthesis"] # D7
    end
  end

  # The exit label of the row a CONTINUATION fired: the ONE band→band rows
  # are still unique (a band's repeat; a hand-off's target carries a distinct
  # guard), so the unique-(from, to) lookup holds there — but decompose → a
  # band has TWO rows since I57, and walk() reads THOSE from the preview's
  # matched row (the instrument's one reader), never from a lookup.
  def continuation_exit(from, to)
    rows = conn[:phase_transitions]
           .where(from_phase: from, event: "phase_complete", to_phase: to).all
    raise "walk derivation: #{rows.size} rows connect #{from} → #{to}" unless rows.size == 1

    rows.first[:phase_kind_exit]
  end

  # ── the trace abstraction (§S3.4): a repeat removes the atoms feeding
  #    that band's queue; a hand-off/promotion plants a complete `to` phase.

  def remove_atoms_feeding(quest_id, band, atoms)
    close = case band
            when "settle", "corroborate" then %w[FU FT] # filed open questions
            when "explore" then %w[FU]                  # filed UNTOUCHED (FT is worked)
            when "survey" then %w[FU UU]                # untouched open, filed or not
            end
    close.each do |k|
      next unless atoms[k]

      conn[:frontier_entries].where(id: atoms[k][:entry])
                             .update(state: "closed", closed_at: Time.now, closure_type: "fetch")
    end
    return unless atoms["L"]

    # settle: the open claim under the active chapter terminalised;
    # corroborate: the owed line's derivation removed AND the claim root
    # terminalised (measured: removing the derivation alone leaves the claim
    # an OPEN claim under the active chapter — settle's claims predicate
    # still counts it, the queue never drains, the trace cycles).
    conn[:claims].where(id: atoms["L"][:claim]).update(terminal_type: "primary-empirical",
                                                       terminal_basis: "walker-drain")
    conn[:claim_derivations].where(id: atoms["L"][:derivations]).delete if band == "corroborate"
  end

  def plant_complete_phase(quest_id, kind)
    conn[:phases].insert(user_id: conn[:quests].where(id: quest_id).get(:user_id),
                         quest_id: quest_id, kind: kind,
                         round_no: conn[:phases].where(quest_id: quest_id, kind: kind).count + 1,
                         attempt_no: 1, state: "complete",
                         started_at: Time.now - 30, ended_at: Time.now - 20,
                         created_at: Time.now)
  end

  # THE BUILD ABSTRACTION (I57 §S3.4): after ANY step that mints `decompose`
  # (a loop row or a build-return), plant the build's effects BEFORE the next
  # boundary — one evidence row per unmined citable source, one
  # `chapter_builds` declaration per active chapter — so `v_decompose_remaining`
  # and `v_unbuilt_chapters` read 0 at the next decompose boundary. Without it
  # the trace cycles through the loop row.
  def run_build_round(quest_id, phase_id:)
    user_id = conn[:quests].where(id: quest_id).get(:user_id)
    conn[:v_unmined_sources].where(quest_id: quest_id).each do |src|
      size = conn[:sources].where(id: src[:source_id]).get(:snapshot_byte_count) || 16
      conn[:evidence].insert(user_id: user_id, quest_id: quest_id,
                             source_id: src[:source_id],
                             reading: "mined by the walker's build round",
                             byte_start: 0, byte_end: [size - 1, 7].min, snapshot_byte_count: size)
    end
    conn[:chapters].where(quest_id: quest_id, state: "active").each do |c|
      conn[:chapter_builds].insert(user_id: user_id, quest_id: quest_id, chapter_id: c[:id],
                                   phase_id: phase_id, note: "the walker's build round")
    end
  end

  # ── THE LAW (§S3.3), asserted per step from the READ values ──────

  def assert_step_law(label, from:, stop:, reads:, exit_kind:, verdict:, quest_id:,
                      boundary_phase_id:, planted_counts: nil)
    own = reads[:own].to_i
    values = reads[:values]
    survey = values.value("v_survey_queue")
    staged = values.value("v_staged_proposals")

    refute_includes %i[quest_done stopped], verdict, "#{label}: never quest-done or stopped"
    if conn[:quests].where(id: quest_id).get(:state) == "paused"
      assert_equal "staged-wait", exit_kind,
                   "#{label}: a paused state outside the staged-wait row is forbidden"
    end

    if values.value("v_sections_to_draft").positive? &&
       values.value("bare_claims").zero? && values.value("unreferenced").zero? &&
       values.value("dual_arm_claims").zero? && values.value("under_parented").zero?
      # I66 continuous-acceptance §G6 RULE 0 (§S2.5): the loop yields before
      # the repeat, the hand-offs and the termini — a scoped synthesis draft
      # round is minted, silent, the quest active, no marker.
      assert_equal :entered, verdict, "#{label}: rule 0 enters the section loop"
      assert_equal "section-loop", exit_kind, "#{label}: the loop's entry row"
      assert_equal "synthesis", conn[:phases].where(quest_id: quest_id)
                                   .order(Sequel.desc(:id)).first[:kind],
                   "#{label}: the scoped draft round is minted"
      assert_empty marker_of(boundary_phase_id), "#{label}: the loop entry is silent (a route is not a stop)"
      assert_equal "active", conn[:quests].where(id: quest_id).get(:state), "#{label}: the loop entry never pauses"
    elsif own.positive?
      # rule 1: continuation, the repeat — from the READ value (own > 0 with
      # NOTHING draftable: rule 0 owns the draftable case, I66 §G6)
      assert_equal :entered, verdict, "#{label}: own=#{own} repeats"
      assert_equal exit_kind, "#{from}-repeat", "#{label}: the repeat row's exit"
      assert_empty marker_of(boundary_phase_id), "#{label}: the repeat is silent (a route is not a stop)"
    elsif exit_kind == "theta-band-handoff"
      # rule 2: a hand-off never targets an empty band (the READ target
      # queue is asserted by the caller); no marker.
      assert_equal :entered, verdict, "#{label}: the hand-off enters"
      assert_empty marker_of(boundary_phase_id), "#{label}: the hand-off is silent"
    elsif stop == "churn" && survey.positive?
      # rule 3: the promote — no marker, no lifecycle row, churn keeps digging
      assert_equal "map-promote", exit_kind, "#{label}: churn promotes"
      assert_equal :entered, verdict, "#{label}: the promote enters"
      assert_empty marker_of(boundary_phase_id), "#{label}: no marker on a promote"
      assert_empty conn[:quest_lifecycle_events].where(quest_id: quest_id).all,
                   "#{label}: no lifecycle row on a promote"
    elsif exit_kind == "counter-exit"
      # I57's rule 3b: the build-return — a ROUTE, not a stop. The band's own
      # queue reads 0 and build work stands (unbuilt ∨ unmined, the READ
      # values): the boundary returns to the build, silent, the quest active.
      assert_equal :entered, verdict, "#{label}: the build-return enters"
      assert_equal "decompose", conn[:phases].where(quest_id: quest_id)
                                   .order(Sequel.desc(:id)).first[:kind],
                   "#{label}: the build-return mints a decompose round"
      assert_empty marker_of(boundary_phase_id), "#{label}: no marker on a build-return"
      assert_empty conn[:quest_lifecycle_events].where(quest_id: quest_id).all,
                   "#{label}: no lifecycle row on a build-return"
      assert_equal "active", conn[:quests].where(id: quest_id).get(:state),
                   "#{label}: the build-return never pauses"
    elsif staged.positive?
      # rule 4: the staged-wait — the full ledgered pause, byte-checked
      assert_equal "staged-wait", exit_kind, "#{label}: the staged-wait fires before the termini"
      assert_equal :paused, verdict, "#{label}: the staged-wait pauses"
      assert_equal "paused", conn[:quests].where(id: quest_id).get(:state), "#{label}: the quest waits"
      note = conn[:quest_lifecycle_events].where(quest_id: quest_id).order(Sequel.desc(:occurred_at))
                                          .first&.fetch(:note).to_s
      rendered = format(Kquest::Orchestrator::PhaseRunner::STAGED_WAIT_REASON,
                        **(planted_counts || {}))
      assert_equal "PROCESS_STOP: staged-wait at phase #{conn[:phases].where(id: boundary_phase_id).get(:round_no)} (#{from}) — #{rendered} — route: staged-wait",
                   note, "#{label}: the ledgered pause's note is the frozen reason with the counts"
      marker = marker_of(boundary_phase_id)
      assert_equal "staged-wait", marker["rule_id"], "#{label}: the marker's rule_id"
      refute_empty marker, "#{label}: the marker carries the reason"
    elsif stop == "scope-complete"
      # rule 5: the scope-complete terminus — a route, NOT a stop; NO marker
      assert_equal "queue-drained-exit", exit_kind, "#{label}: the drained exit"
      assert_equal :entered, verdict, "#{label}: synthesis is entered"
      assert_equal "synthesis", conn[:phases].where(quest_id: quest_id)
                                   .order(Sequel.desc(:id)).first[:kind]
      assert_empty marker_of(boundary_phase_id), "#{label}: NO marker on the scope-complete route"
    else
      # rule 6: churn's map-empty terminus — the marker carries the note and
      # names the residue (v_frontier_open, read through the real GuardValues)
      assert_equal "map-empty-exit", exit_kind, "#{label}: churn's honest terminus"
      assert_equal :entered, verdict, "#{label}: synthesis is entered"
      assert_equal "synthesis", conn[:phases].where(quest_id: quest_id)
                                   .order(Sequel.desc(:id)).first[:kind]
      marker = marker_of(boundary_phase_id)
      assert_equal "map-empty-exit", marker["rule_id"], "#{label}: the blind-spot marker"
      assert marker["reason"].to_s.start_with?("map empty, budget unspent"),
             "#{label}: the reason starts with the blind-spot note"
      open_count = reads[:values].value("v_frontier_open")
      assert_includes marker["reason"].to_s,
                      format("%{open} open question(s)", open: open_count),
                      "#{label}: the residue is named, never silent"
    end
  end
  def walk(quest_id:, from:, stop:, theta:, boundary:, atoms:, label:, planted_counts: {})
    terminus = nil
    conn.transaction(savepoint: true) do
      conn[:quests].where(id: quest_id).update(theta: theta, stop: stop)
      config = @runner.send(:read_config, conn[:quests].where(id: quest_id).first)
      phase_id = boundary
      current = from
      steps = 0
      loop do
        steps += 1
        flunk("#{label}: the trace failed at #{MAX_STEPS} steps — a cycle") if steps > MAX_STEPS

        reads = read_values(quest_id, current, stop, config, deep: current == "decompose")
        # THE LAW'S OWN CASCADE over the READ values names the expected exit —
        # the band cascade (§S3.3a, with I57's rule 3b) or the decompose
        # cascade (I57 §S3.3b, D1–D7). §S3.1's instrument: at the CELL (the
        # walk's first step) the matched row comes through preview_boundary,
        # CROSS-CHECKING the derivation against the real first-match table —
        # and at every DECOMPOSE step, because decompose → a band has TWO
        # rows since I57 (the θ hand-off and the θ-free owed row) and
        # decompose → decompose has two (the loop rows): the preview's
        # MATCHED ROW is the fired row there, never a unique lookup. Band
        # continuations keep I56's unique-(from, to) lookup (each band block
        # has exactly one row per target).
        exit_kind, to_phase =
          if current == "decompose"
            derive_decompose_exit(stop, theta, reads)
          else
            derive_exit(current, stop, theta, reads, quest_id, config)
          end
        row = nil
        if steps == 1 || current == "decompose"
          dry = @runner.preview_boundary(quest_id: quest_id, event: "phase_complete")
          ordinal = dry.dig(:transition, :ordinal)
          row = ordinal && conn[:phase_transitions].where(ordinal: ordinal).first
          assert_equal exit_kind, row && row[:phase_kind_exit],
                       "#{label} step #{steps}: the derived cascade matches the real first-match table"
          assert_equal to_phase, row && row[:to_phase],
                       "#{label} step #{steps}: the derived target matches the matched row"
          @matched_ordinals << ordinal
          # THE ZEROS CONSTRAINT (I57 §S3.1/D7): decompose is not zeros-exempt,
          # so a trace that passes through a decompose boundary carries a
          # zeros-clean graph — asserted at EVERY decompose cell.
          assert dry.fetch(:zeros_ok),
                 "#{label} step #{steps}: zeros_ok must hold at a decompose cell" if current == "decompose"
        end

        verdict = @runner.evaluate_boundary(
          quest: conn[:quests].where(id: quest_id).first,
          phase: conn[:phases].where(id: phase_id).first,
          config: config,
          event: "phase_complete"
        )
        @cells += 1

        marker = marker_of(phase_id)
        if verdict == :paused || marker.any?
          assert_step_law("#{label} step #{steps}", from: current, stop: stop, reads: reads,
                          exit_kind: exit_kind, verdict: verdict, quest_id: quest_id,
                          boundary_phase_id: phase_id, planted_counts: planted_counts)
          terminus = [verdict, exit_kind, marker["rule_id"]]
          raise Sequel::Rollback
        end
        minted = conn[:phases].where(quest_id: quest_id).order(Sequel.desc(:id)).first[:kind]
        if minted == "synthesis"
          assert_step_law("#{label} step #{steps}", from: current, stop: stop, reads: reads,
                          exit_kind: exit_kind, verdict: verdict, quest_id: quest_id,
                          boundary_phase_id: phase_id, planted_counts: planted_counts)
          terminus = [:entered, exit_kind, marker["rule_id"]]
          raise Sequel::Rollback
        end

        # a continuation, under the trace abstraction (§S3.4):
        if current == "decompose"
          # D1/D2/D3's hand-off or promote, or D4's loop — the fired row is
          # the PREVIEW'S MATCHED ROW (never a unique lookup; decompose →
          # settle has two rows since I57)
          assert_equal exit_kind, row[:phase_kind_exit],
                       "#{label} step #{steps}: the fired row is the matched row"
          assert_equal minted, row[:to_phase], "#{label} step #{steps}: the target"
          assert_empty marker, "#{label} step #{steps}: the decompose continuation is silent"
          assert_empty conn[:quest_lifecycle_events].where(quest_id: quest_id).all,
                       "#{label} step #{steps}: no lifecycle row on a decompose continuation"
          assert_equal "active", conn[:quests].where(id: quest_id).get(:state)
          current = minted
          phase_id = plant_complete_phase(quest_id, minted)
          run_build_round(quest_id, phase_id: phase_id) if minted == "decompose" # D4 → the build round
        elsif minted == current
          # the repeat: from the unique (band, band) row
          exit_kind = continuation_exit(current, minted)
          assert_equal "#{current}-repeat", exit_kind, "#{label} step #{steps}: the repeat row's exit"
          assert_empty marker, "#{label} step #{steps}: the repeat is silent"
          assert_equal "active", conn[:quests].where(id: quest_id).get(:state)
          remove_atoms_feeding(quest_id, current, atoms)
        elsif minted == "decompose"
          # I57's rule 3b: the build-return — the band's drained boundary
          # returns to the build; from a band the (from, to) row is unique,
          # and the BUILD ABSTRACTION runs the round
          assert_equal "counter-exit", continuation_exit(current, minted),
                       "#{label} step #{steps}: the build-return row's exit"
          assert_empty marker, "#{label} step #{steps}: the build-return is silent"
          assert_empty conn[:quest_lifecycle_events].where(quest_id: quest_id).all,
                       "#{label} step #{steps}: no lifecycle row on a build-return"
          assert_equal "active", conn[:quests].where(id: quest_id).get(:state)
          current = minted
          phase_id = plant_complete_phase(quest_id, minted)
          run_build_round(quest_id, phase_id: phase_id)
        else
          # a band-to-band continuation — the churn promote or the θ hand-off:
          # unique (from, to) from a band
          fired = continuation_exit(current, minted)
          assert_equal exit_kind, fired,
                       "#{label} step #{steps}: the fired row's exit"
          assert_empty marker, "#{label} step #{steps}: the continuation is silent"
          if fired == "map-promote"
            assert_equal "churn", stop, "#{label} step #{steps}: the promote fires under churn"
            assert_operator reads[:values].value("v_survey_queue"), :>, 0,
                            "#{label} step #{steps}: the map is non-empty (the READ value)"
            assert_empty conn[:quest_lifecycle_events].where(quest_id: quest_id).all,
                         "#{label} step #{steps}: no lifecycle row on a promote"
          else
            assert_equal "theta-band-handoff", fired,
                         "#{label} step #{steps}: a band-to-band continuation is a hand-off"
            target_queue = BANDS[minted]
            if target_queue
              assert_operator read_values(quest_id, minted, stop, config)[:values].value(target_queue), :>,
                             0, "#{label} step #{steps}: a hand-off never targets an empty band"
            end
          end
          current = minted
          phase_id = plant_complete_phase(quest_id, minted)
        end
      end
    end
    terminus
  end
  def test_every_band_every_shape_both_stops_every_theta_obeys_the_single_step_law
    termini = Hash.new { |h, k| h[k] = {} }
    BANDS.each_key do |from|
      # §S3.2's lattice, proven BEFORE the walk: the 16 atom shapes read as 16
      # DISTINCT guard vectors through the real GuardValues (the four band
      # queues; L is the only atom that lifts corroborate without settle, so
      # every subset is distinguishable — the I56 verdict measured 12 vectors
      # from a broken L plant, its duplicates all settling equal to corroborate).
      mints = SHAPES.map do |shape|
        user_id, quest_id, boundary, atoms = mint_walker_quest(from, shape)
        values = Kquest::Orchestrator::GuardValues.new(
          conn: conn, quest: conn[:quests].where(id: quest_id).first, phase: nil,
          config: @runner.send(:read_config, conn[:quests].where(id: quest_id).first),
          session_id: nil, watcher: nil
        )
        [shape, user_id, quest_id, boundary, atoms,
         BANDS.values.to_h { |g| [g, values.value(g)] }]
      end
      vectors = mints.map(&:last)
      assert_equal 16, vectors.uniq.size,
                   "band #{from}: the 16 atom shapes must read as 16 distinct guard vectors " \
                   "(got #{vectors.uniq.size}: #{vectors.uniq.inspect})"
      mints.each do |shape, user_id, quest_id, boundary, atoms, _vector|
        STOPS.each do |stop|
          THETAS.each do |theta|
            label = "#{from} [#{shape.join('+')}] #{stop} θ=#{theta}"
            t = walk(quest_id: quest_id, from: from, stop: stop, theta: theta,
                     boundary: boundary, atoms: atoms, label: label)
            termini[[from, shape, stop]][theta] = t
          end
        end
      end
    end

    # §S3.4: the terminus — (synthesis | paused), the exit label, the
    # marker's rule_id — is identical across the three θ values.
    # I66 continuous-acceptance §G6 re-aim (rule 0, §S2.5): the trace ends at
    # its FIRST synthesis mint — now possibly the loop's scoped draft round.
    # WHICH path closes a section's questions is θ-shaped (a repeat removes
    # the atoms feeding ITS band's queue), so a rule-0 end is lawful on one
    # θ's path and not another's; the laws kept: (i) every end is one of the
    # two lawful tuples — the loop entry [:entered, "section-loop", nil] or
    # the θ-invariant stop-dial terminus (asserted per-boundary, θ-invariant,
    # by the arm-(a) proof in continuous_acceptance_walker_test.rb); (ii)
    # traces that reach the stop-dial terminus still end identically across θ.
    termini.each do |(from, shape, stop), by_theta|
      loop_ends, terminus_ends = by_theta.values.partition { |t| t[1] == "section-loop" }
      loop_ends.each do |t|
        assert_equal [:entered, "section-loop", nil], t,
                     "#{from} [#{shape.join('+')}] #{stop}: a rule-0 end is the loop entry"
      end
      assert_operator terminus_ends.uniq.size, :<=, 1,
                      "the stop-dial terminus differs by θ for #{from} [#{shape.join('+')}] #{stop}: #{by_theta.inspect}"
    end

    # §S3.6(b), over every cell this sweep matched: the shadowed block
    # (base `280d3df` ordinals 42–45 → live ordinals 53–56) never fired.
    bad = @matched_ordinals.compact.select { |o| SHADOWED_ORDINALS.cover?(o) }
    assert_empty bad, "the shadowed block fired in the sweep: #{bad.inspect}"
    assert_operator @matched_ordinals.compact.size, :>=, 384,
                   "the sweep walked every cell (first steps only)"
  end

  # ── I57 §S3.2(B): THE DECOMPOSE SWEEP — from = decompose × 16 shapes ×
  #    both build states × both stops × every θ = 192 first-step cells under
  #    the decompose cascade (D1–D7), the build dimension read as intended
  #    once per plant, and the build abstraction running the loop step.

  def decompose_cell(quest_id:, stop:, theta:, boundary:, label:, planted_counts: nil)
    conn.transaction(savepoint: true) do
      conn[:quests].where(id: quest_id).update(theta: theta, stop: stop)
      config = @runner.send(:read_config, conn[:quests].where(id: quest_id).first)
      reads = read_values(quest_id, "decompose", stop, config, deep: true)
      exit_kind, to_phase = derive_decompose_exit(stop, theta, reads)
      dry = @runner.preview_boundary(quest_id: quest_id, event: "phase_complete")
      ordinal = dry.dig(:transition, :ordinal)
      row = ordinal && conn[:phase_transitions].where(ordinal: ordinal).first
      assert_equal exit_kind, row && row[:phase_kind_exit],
                   "#{label}: the derived cascade matches the real first-match table"
      assert_equal to_phase, row && row[:to_phase], "#{label}: the derived target"
      @matched_ordinals << ordinal
      assert dry.fetch(:zeros_ok), "#{label}: zeros_ok at the decompose cell"
      verdict = @runner.evaluate_boundary(
        quest: conn[:quests].where(id: quest_id).first,
        phase: conn[:phases].where(id: boundary).first,
        config: config,
        event: "phase_complete"
      )
      @cells += 1
      minted = conn[:phases].where(quest_id: quest_id).order(Sequel.desc(:id)).first[:kind]
      marker = marker_of(boundary)
      if verdict == :paused || marker.any? || minted == "synthesis"
        # D5/D6/D7: the terminus, with the full effects
        assert_step_law(label, from: "decompose", stop: stop, reads: reads,
                        exit_kind: exit_kind, verdict: verdict, quest_id: quest_id,
                        boundary_phase_id: boundary, planted_counts: planted_counts)
      else
        # D1/D2/D3/D4: a continuation — the fired row is the matched row
        assert_equal exit_kind, row[:phase_kind_exit], "#{label}: the fired row"
        assert_equal minted, row[:to_phase], "#{label}: the target"
        assert_empty marker, "#{label}: the decompose continuation is silent"
        assert_empty conn[:quest_lifecycle_events].where(quest_id: quest_id).all,
                     "#{label}: no lifecycle row on a decompose continuation"
        assert_equal "active", conn[:quests].where(id: quest_id).get(:state),
                     "#{label}: the quest stays active"
      end
      raise Sequel::Rollback
    end
  end

  def test_the_decompose_sweep_obeys_the_cascade_on_192_first_step_cells
    mints = {}
    count = 0
    SHAPES.each do |shape|
      BUILDS.each do |build|
        user_id, quest_id, boundary, atoms = mint_walker_quest("decompose", shape, build: build.to_sym)
        # the build dimension reads as intended through the real GuardValues,
        # ONCE PER PLANT (§S3.2): clean → 0/0; full → ≥1 unbuilt, 1 unmined.
        values = Kquest::Orchestrator::GuardValues.new(
          conn: conn, quest: conn[:quests].where(id: quest_id).first, phase: nil,
          config: @runner.send(:read_config, conn[:quests].where(id: quest_id).first),
          session_id: nil, watcher: nil
        )
        unbuilt = values.value("v_unbuilt_chapters")
        unmined = values.value("v_decompose_remaining")
        if build == "clean"
          assert_equal 0, unbuilt, "[#{shape.join('+')}] clean: nothing unbuilt"
          assert_equal 0, unmined, "[#{shape.join('+')}] clean: nothing unmined"
        else
          assert_operator unbuilt, :>=, 1, "[#{shape.join('+')}] full: the second chapter is unbuilt"
          assert_equal 1, unmined, "[#{shape.join('+')}] full: the staged source is unmined"
        end
        mints[[shape, build]] = [user_id, quest_id, boundary, atoms]
      end
    end
    mints.each do |(shape, build), (user_id, quest_id, boundary, atoms)|
      STOPS.each do |stop|
        THETAS.each do |theta|
          label = "decompose [#{shape.join('+')}] #{build} #{stop} θ=#{theta}"
          decompose_cell(quest_id: quest_id, stop: stop, theta: theta, boundary: boundary, label: label)
          count += 1
        end
      end
    end
    assert_equal 192, count, "16 shapes × 2 build states × both stops × every θ"
    bad = @matched_ordinals.compact.select { |o| SHADOWED_ORDINALS.cover?(o) }
    assert_empty bad, "the shadowed block fired in the decompose sweep: #{bad.inspect}"
  end

  # I57 §S3.2(B): the FULL decompose traces for the named subset — owed → the
  # band → the build → the terminus — under the build abstraction (§S3.4),
  # with the terminus θ-invariance asserted for every (shape, build, stop).
  def test_the_decompose_traces_run_owed_band_build_terminus_at_every_theta
    termini = Hash.new { |h, k| h[k] = {} }
    TRACE_SHAPES.each do |shape|
      BUILDS.each do |build|
        user_id, quest_id, boundary, atoms = mint_walker_quest("decompose", shape, build: build.to_sym)
        STOPS.each do |stop|
          THETAS.each do |theta|
            label = "trace decompose [#{shape.join('+')}] #{build} #{stop} θ=#{theta}"
            t = walk(quest_id: quest_id, from: "decompose", stop: stop, theta: theta,
                     boundary: boundary, atoms: atoms, label: label)
            termini[[shape, build, stop]][theta] = t
          end
        end
      end
    end
    termini.each do |(shape, build, stop), by_theta|
      # I66 continuous-acceptance §G6 re-aim (rule 0, §S2.5): the same law as
      # the band traces — the first synthesis mint may lawfully be the loop's
      # draft round on one θ's path (its repeat closed a section's questions)
      # and not another's; the loop-entry tuple is invariant in form, and the
      # traces reaching the stop-dial terminus remain θ-invariant.
      loop_ends, terminus_ends = by_theta.values.partition { |t| t[1] == "section-loop" }
      loop_ends.each do |t|
        assert_equal [:entered, "section-loop", nil], t,
                     "trace [#{shape.join('+')}] #{build} #{stop}: a rule-0 end is the loop entry"
      end
      assert_operator terminus_ends.uniq.size, :<=, 1,
                      "the stop-dial terminus differs by θ for trace [#{shape.join('+')}] #{build} #{stop}: #{by_theta.inspect}"
      refute_includes %i[quest_done stopped], by_theta.values.map(&:first).uniq,
                      "the trace [#{shape.join('+')}] #{build} #{stop} never quest-done or stopped"
    end
    bad = @matched_ordinals.compact.select { |o| SHADOWED_ORDINALS.cover?(o) }
    assert_empty bad, "the shadowed block fired in the decompose traces: #{bad.inspect}"
  end

  # I57 §S3.2(C): THE MIXED-BUILD SLICES — D4's two rows fire SEPARATELY at
  # a decompose boundary (unbuilt only → the coverage row; unmined only →
  # the DR-29 row), and rule 3b fires from a band on the UNMINED disjunct
  # alone (36 cells).
  def test_the_mixed_build_slices_fire_d4s_two_rows_and_rule_3b_separately
    count = 0
    # decompose × {} × {unbuilt only, unmined only} × both stops × every θ (12)
    STOPS.each do |stop|
      THETAS.each do |theta|
        # unbuilt only: chapter 1 active with no signal, nothing unmined → row 52 (I66 §G6: 48 +4)
        user_id, quest_id, boundary, _atoms = mint_walker_quest("decompose", [])
        conn.transaction(savepoint: true) do
          conn[:quests].where(id: quest_id).update(theta: theta, stop: stop)
          dry = @runner.preview_boundary(quest_id: quest_id, event: "phase_complete")
          @matched_ordinals << dry.dig(:transition, :ordinal)
          assert_equal 52, dry.dig(:transition, :ordinal),
                       "unbuilt only → D4's coverage row (52), θ=#{theta} #{stop}"
          assert_equal "v_unbuilt_chapters > 0", conn[:phase_transitions].where(ordinal: dry.dig(:transition, :ordinal)).get(:guard)
          @cells += 1
          raise Sequel::Rollback
        end
        count += 1
        # unmined only: chapter 1 declared built, one staged unmined source → row 51 (I66 §G6: 47 +4)
        user_id, quest_id, boundary, _atoms = mint_walker_quest("decompose", [], build: :clean)
        OrchestratorFixtures.mint_source(conn, user_id: user_id, quest_id: quest_id,
                                         snapshot: "the slice's unmined bytes")
        conn.transaction(savepoint: true) do
          conn[:quests].where(id: quest_id).update(theta: theta, stop: stop)
          dry = @runner.preview_boundary(quest_id: quest_id, event: "phase_complete")
          @matched_ordinals << dry.dig(:transition, :ordinal)
          assert_equal 51, dry.dig(:transition, :ordinal),
                       "unmined only → D4's DR-29 row (51), θ=#{theta} #{stop}"
          assert_equal "v_decompose_remaining > 0", conn[:phase_transitions].where(ordinal: dry.dig(:transition, :ordinal)).get(:guard)
          @cells += 1
          raise Sequel::Rollback
        end
        count += 1
      end
    end
    assert_equal 12, count, "the decompose mixed slices"
    # each band × {} × {unmined only} × both stops × every θ (24) — rule 3b
    # fires on the UNMINED disjunct alone (chapter 1 is declared built)
    band_count = 0
    BANDS.each_key do |from|
      STOPS.each do |stop|
        THETAS.each do |theta|
          user_id, quest_id, boundary, _atoms = mint_walker_quest(from, [], build: :clean)
          OrchestratorFixtures.mint_source(conn, user_id: user_id, quest_id: quest_id,
                                           snapshot: "the band slice's unmined bytes")
          conn.transaction(savepoint: true) do
            conn[:quests].where(id: quest_id).update(theta: theta, stop: stop)
            dry = @runner.preview_boundary(quest_id: quest_id, event: "phase_complete")
            ordinal = dry.dig(:transition, :ordinal)
            row = conn[:phase_transitions].where(ordinal: ordinal).first
            @matched_ordinals << ordinal
            assert_equal ["decompose", "counter-exit"], [row[:to_phase], row[:phase_kind_exit]],
                         "#{from} drained with only an unmined source returns to the build"
            assert_equal "#{BANDS[from]} = 0 AND v_unbuilt_chapters > 0 OR v_decompose_remaining > 0",
                         row[:guard], "the build-return's guard: Q = 0 ∧ (unbuilt ∨ unmined)"
            assert dry.fetch(:zeros_ok), "zeros_ok holds (the build-return row is a band row)"
            @cells += 1
            raise Sequel::Rollback
          end
          band_count += 1
        end
      end
    end
    assert_equal 24, band_count, "the band mixed slices"
    bad = @matched_ordinals.compact.select { |o| SHADOWED_ORDINALS.cover?(o) }
    assert_empty bad, "the shadowed block fired in the mixed slices: #{bad.inspect}"
  end

  # ── THE STAGED SLICE (AC1e + D1): staged rows block a terminus, never
  #    work — either stop, an empty owed set, and a staged chapter AND a
  #    staged question both count.

  def test_the_staged_slice_blocks_the_termini_and_never_the_promote
    [{"settle" => []}, {"explore" => %w[UU]}, {"survey" => []}, {"corroborate" => []}].each do |from_by_shape|
      from = from_by_shape.keys.first
      shape = from_by_shape[from]
      user_id, quest_id, boundary, atoms = mint_walker_quest(from, shape)
      user = conn[:users].where(id: user_id).first
      # I57: a staged row blocks a TERMINUS, never WORK — with chapter 1
      # unbuilt the build-return (rule 3b) would fire before the staged-wait,
      # so this slice declares the build done (the AC5 twin proves the
      # unbuilt variant at the boundary file, and the walker's own traces
      # cross the build-return → the decompose staged-wait under the build
      # abstraction whenever the plants leave it unbuilt).
      conn[:chapter_builds].insert(user_id: user_id, quest_id: quest_id,
                                   chapter_id: conn[:chapters].where(quest_id: quest_id, position: 1).get(:id),
                                   phase_id: boundary, note: "the staged slice's done build")
      conn[:chapters].insert(user_id: user_id, quest_id: quest_id, position: 2,
                             title: "a staged chapter", state: "proposed", source: "propose")
      staged_q = need(user_id, quest_id,
                      conn[:phases].where(quest_id: quest_id).order(:created_at).first[:id],
                      conn[:chapters].where(quest_id: quest_id, position: 1).get(:id),
                      filed: false)
      conn[:frontier_entries].where(id: staged_q[:entry]).update(state: "proposed")
      counts = Kquest::Queries::StagedProposals.new(conn: conn).counts(quest_id: quest_id)
      assert_equal({chapters: 1, questions: 1}, counts, "a staged chapter AND a staged question both count")

      STOPS.each do |stop|
        THETAS.each do |theta|
          label = "staged #{from} [#{shape.join('+')}] #{stop} θ=#{theta}"
          walk(quest_id: quest_id, from: from, stop: stop, theta: theta, boundary: boundary,
               atoms: atoms.merge("STAGED" => true), label: label, planted_counts: counts)
        end
      end
    end
  end

  # THE BUDGET ARM (§S3.5): the sweep fires the stop event itself ──

  def test_the_budget_arm_routes_every_crossing_to_synthesis_for_churn_and_never_pauses
    BUDGET_FROMS.each do |from|
      # the plant anchors its own claims now (I57's zeros constraint), so the
      # decompose boundary reads zeros-clean without a separate anchor
      user_id, quest_id, boundary, _atoms = mint_walker_quest(from, %w[FU])
      STOPS.each do |stop|
        THETAS.each do |theta|
          BUDGET_BUDGETS.each do |budget|
            label = "budget #{from} #{budget} #{stop} θ=#{theta}"
            t = budget_cell(quest_id: quest_id, from: from, stop: stop, theta: theta,
                            boundary: boundary, budget: budget, label: label)
            if stop == "churn"
              assert_equal [:entered, "route-to-synthesis"], t[0, 2],
                           "#{label}: churn's crossing routes to synthesis, never pauses"
              assert_includes %w[SR-02 SR-03 SR-04 SR-01], t[2],
                              "#{label}: the SR id rides the marker"
              # (the "quest stays active" state read lives INSIDE the rolled-
              # back savepoint's aftermath — always the mint state; the
              # :entered verdict above already carries the no-pause property)
            elsif (from == "decompose" && budget != "phases") ||
                  (%w[explore survey].include?(from) && budget == "phases")
              assert_equal [:paused, "pause-and-present"], t[0, 2],
                           "#{label}: the scope-complete checkpoint pause is unchanged (BACKLOG V3-lead)"
            else
              assert_equal [:entered, "route-to-synthesis"], t[0, 2],
                           "#{label}: a scope-complete crossing with no checkpoint row routes to synthesis"
            end
          end
        end
      end
    end

    bad = @matched_ordinals.compact.select { |o| SHADOWED_ORDINALS.cover?(o) }
    assert_empty bad, "the shadowed block fired in the budget arm: #{bad.inspect}"
  end

  # ── THE BUDGET ARM'S BIND HALF (I65 §S2.7/AC12, R5 — the table's half) ──

  # The crossing's synthesis round is the never-reportless leg. ≥ 1 accepted
  # section: the round completes only with a standing bound version — the
  # round's own residue, planted here (the BIND act itself is proven through
  # the real runner + harness in level_assembly_test, AC12's runner half) —
  # and the round's completion boundary PAUSES at the finisher's
  # pause-and-present row, never quest-done without the operator. ZERO
  # accepted: the finish is refused in-turn (the contract's frozen
  # finish-requires-bound-version line), and the capped attempt's SR-08
  # retry-cap pause presents the quest — never done reportless.
  def test_the_budget_arm_binds_the_accepted_set_and_never_ends_reportless
    # ── shape 1: the crossing with an accepted section ──────────────────
    BUDGET_BUDGETS.each do |budget|
      user_id, quest_id, boundary, atoms = mint_walker_quest("settle", %w[FU])
      label = "bind-half #{budget}"
      conn.transaction(savepoint: true) do
        conn[:quests].where(id: quest_id).update(theta: THETAS.first, stop: "scope-complete")
        session_id = conn[:sessions].insert(user_id: user_id, quest_id: quest_id,
                                            phase_id: boundary, mode: "autonomous",
                                            driver: "orchestrator", model: "test-model")
        plant_budget(quest_id: quest_id, boundary: boundary, budget: budget,
                     session_id: session_id)
        config = @runner.send(:read_config, conn[:quests].where(id: quest_id).first)
        # the crossing leg: the sweep fires before the table (§S2.7) — the
        # synthesis round is minted
        verdict = @runner.evaluate_boundary(
          quest: conn[:quests].where(id: quest_id).first,
          phase: conn[:phases].where(id: boundary).first, config: config,
          event: "phase_complete")
        assert_equal :entered, verdict, "#{label}: the crossing routes to synthesis"
        synthesis = conn[:phases].where(quest_id: quest_id, kind: "synthesis")
                      .order(Sequel.desc(:id)).first
        # the bind's residue: the outline, the accepted section bound in the
        # standing version, and the chapter/report accepts the owed reader
        # reads (the levels ran before the crossing — stamps newer than the
        # section's accept, the report accept newest)
        Kquest::Queries::ReportBaseline.write!(conn, quest_id: quest_id,
                                               session_id: session_id)
        question_id = atoms.fetch("FU").fetch(:entry)
        accept_phase_id = conn[:phases].insert(
          user_id: user_id, quest_id: quest_id, kind: "verification", round_no: 1,
          attempt_no: 1, state: "complete", started_at: Time.now - 400,
          ended_at: Time.now - 390,
          result: Sequel.lit("?::jsonb", JSON.generate(
            "section_review" => {"verdicts" => {"1.1" => "accept"}}
          ))
        )
        chapter_accept_id = conn[:phases].insert(
          user_id: user_id, quest_id: quest_id, kind: "verification", round_no: 2,
          attempt_no: 1, state: "complete", started_at: Time.now - 380,
          ended_at: Time.now - 370,
          result: Sequel.lit("?::jsonb", JSON.generate(
            "section_review" => {"level" => "chapter", "chapter" => "1", "verdict" => "accept"}
          ))
        )
        conn[:phases].insert(
          user_id: user_id, quest_id: quest_id, kind: "verification", round_no: 3,
          attempt_no: 1, state: "complete", started_at: Time.now - 360,
          ended_at: Time.now - 350,
          result: Sequel.lit("?::jsonb", JSON.generate(
            "section_review" => {"level" => "report", "verdict" => "accept"}
          ))
        )
        version_id = "report-" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10]
        # the round's OWN session (fk_report_versions_session pins
        # (created_session_id, synthesis_phase_id) → sessions(id, phase_id))
        round_session = conn[:sessions].insert(user_id: user_id, quest_id: quest_id,
                                               phase_id: synthesis.fetch(:id),
                                               mode: "autonomous", driver: "orchestrator",
                                               model: "test-model")
        conn[:report_versions].insert(
          id: version_id, user_id: user_id, quest_id: quest_id, version_seq: 1,
          synthesis_phase_id: synthesis.fetch(:id), synthesis_phase_kind: "synthesis",
          created_session_id: round_session, model: "test-model",
          body_blob_key: "reports/quest-#{Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10]}/v001-report-#{Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10]}.md",
          body_sha256: Digest::SHA256.hexdigest("the walker's bound middle"),
          quest_fingerprint: Digest::SHA256.hexdigest("the walker's graph"),
          standing: true, bound_at: Time.now, binding_pass: "i02-9/i14"
        )
        conn[:section_drafts].insert(user_id: user_id, quest_id: quest_id,
                                     section_question_id: question_id,
                                     deliverable: "the walker's accepted prose.",
                                     revision: 1, accepted_at: Time.now - 300,
                                     bound_version_id: version_id)
        # the round's completion leg: the sweep's budget crossing still holds
        # (synthesis is a FINISHER, never a work kind — the any-work-phase
        # sweep rows cannot re-route it) → the finisher's pause-and-present
        conn[:phases].where(id: synthesis.fetch(:id))
                     .update(state: "complete", started_at: Time.now - 60,
                             ended_at: Time.now - 30)
        verdict2 = @runner.evaluate_boundary(
          quest: conn[:quests].where(id: quest_id).first,
          phase: conn[:phases].where(id: synthesis.fetch(:id)).first,
          config: config, event: "phase_complete")
        assert_equal :paused, verdict2,
                     "#{label}: the round pauses at its finisher row, never routes again"
        marker = marker_of(synthesis.fetch(:id))
        assert_equal "pause-and-present", marker["route"],
                     "#{label}: the pause-and-present route (§S2.7)"
        if budget == "phases"
          # the phases budget's crossing is SR-01 (phase_cap): from a finisher
          # NO phase_cap row matches (the finisher rows are budget_exhausted),
          # so the loud fallback pause carries the marker (measured as landed)
          assert_equal "SR-01", marker["rule_id"], "#{label}: SR-01 owns the crossing"
        else
          assert_equal({"web" => "SR-02", "tokens" => "SR-03", "spend" => "SR-04"}[budget],
                       marker["rule_id"], "#{label}: the budget SR owns the crossing")
        end
        assert_equal "paused", conn[:quests].where(id: quest_id).get(:state),
                     "#{label}: the quest pauses for the operator — never quest-done"
        assert_empty conn[:quest_lifecycle_events].where(quest_id: quest_id, to_state: "complete").to_a,
                     "#{label}: no completion behind a zero-coverage crossing without the operator"
        raise Sequel::Rollback
      end
      @cells += 1
    end

    # ── shape 2: the crossing with ZERO accepted sections ───────────────
    user_id, quest_id, boundary, _atoms = mint_walker_quest("settle", %w[FU])
    conn.transaction(savepoint: true) do
      conn[:quests].where(id: quest_id).update(theta: THETAS.first, stop: "scope-complete")
      session_id = conn[:sessions].insert(user_id: user_id, quest_id: quest_id,
                                          phase_id: boundary, mode: "autonomous",
                                          driver: "orchestrator", model: "test-model")
      plant_budget(quest_id: quest_id, boundary: boundary, budget: "web",
                   session_id: session_id)
      config = @runner.send(:read_config, conn[:quests].where(id: quest_id).first)
      verdict = @runner.evaluate_boundary(
        quest: conn[:quests].where(id: quest_id).first,
        phase: conn[:phases].where(id: boundary).first, config: config,
        event: "phase_complete")
      assert_equal :entered, verdict, "bind-half zero-accepted: the crossing routes to synthesis"
      synthesis = conn[:phases].where(quest_id: quest_id, kind: "synthesis")
                    .order(Sequel.desc(:id)).first
      conn[:phases].where(id: synthesis.fetch(:id))
                   .update(state: "complete", started_at: Time.now - 60,
                           ended_at: Time.now - 30, attempt_no: 4)
      # the finish is refused IN-TURN: a synthesis round with no standing
      # bound version cannot end (the frozen finish-requires-bound-version)
      refusal = Kquest::Orchestrator::PhaseContract.new(
        conn: conn, quest: conn[:quests].where(id: quest_id).first,
        phase: conn[:phases].where(id: synthesis.fetch(:id)).first,
        session: {id: session_id, user_id: user_id, quest_id: quest_id,
                  phase_id: synthesis.fetch(:id), model: "test-model"},
        config: config
      ).terminal_remediation
      assert_equal Kquest::Tools::Texts.refusal("report_bind", "finish-requires-bound-version"),
                   refusal, "the round's finish is refused in-turn (§S2.7)"
      # the capped attempt's SR-08 leg: the budget's atoms are REMOVED (the
      # walker's own trace abstraction — a repeat removes the atoms feeding
      # the counter), so the exhausted attempt's own rule owns the route
      conn[:tool_calls].where(quest_id: quest_id).delete
      conn[:usage_events].where(quest_id: quest_id).delete
      verdict2 = @runner.evaluate_boundary(
        quest: conn[:quests].where(id: quest_id).first,
        phase: conn[:phases].where(id: synthesis.fetch(:id)).first,
        config: config, event: "retry_cap_exhausted")
      assert_equal :paused, verdict2, "the capped attempt pauses, never routes"
      marker = marker_of(synthesis.fetch(:id))
      assert_equal "pause-and-present", marker["route"], "the SR-08 pause presents the quest"
      assert_equal "SR-08", marker["rule_id"], "SR-08 owns the retry-cap crossing"
      assert_equal "paused", conn[:quests].where(id: quest_id).get(:state),
                   "the quest pauses — never done reportless (R5)"
      assert_empty conn[:quest_lifecycle_events].where(quest_id: quest_id, to_state: "complete").to_a,
                   "no completion behind a zero-accepted crossing — never reportless"
      note = conn[:quest_lifecycle_events].where(quest_id: quest_id, to_state: "paused")
                     .order(Sequel.desc(:id)).first&.fetch(:note)
      assert note && note.include?("PROCESS_STOP: SR-08") && note.include?("pause-and-present"),
             "the pause note is the loud PROCESS_STOP line: #{note.inspect}"
      # I65-R11 (§S2.7/AC12): the SR-08 pause of a SYNTHESIS phase carries
      # the coverage and the frontier IN THE SAME NOTE — the loud line first,
      # then the payload from the ONE coverage reader (the console shows the
      # same payload). N and the addresses are MEASURED through the reader,
      # never re-derived here.
      coverage = Kquest::Queries::SectionCoverage.new(conn: conn)
                     .call(quest_id: quest_id, user_id: user_id)
      frontier = coverage[:chapters].flat_map { |ch| ch[:sections] }
                                    .reject { |s| s[:state] == "accepted" }
                                    .map { |s| s[:address] }
      expected_payload = " — accepted coverage: #{coverage[:accepted]} of " \
                         "#{coverage[:promised]} — frontier: " \
                         "#{frontier.empty? ? "none" : frontier.join(", ")}"
      assert note.end_with?(expected_payload),
             "the SR-08 note carries the coverage and the frontier (R11): #{note.inspect}"
      raise Sequel::Rollback
    end
    @cells += 1
  end

  # The budget plants (budget_cell's own four, extracted verbatim for the
  # bind-half's cells — the sweep reads the same counters).
  def plant_budget(quest_id:, boundary:, budget:, session_id: nil)
    case budget
    when "web"
      17.times do |i|
        conn[:tool_calls].insert(user_id: rig_user_of(quest_id), quest_id: quest_id,
                                 session_id: session_id, seq: i + 1, tool: "web_search",
                                 args: Sequel.lit("'{}'::jsonb"),
                                 result: Sequel.lit("'{}'::jsonb"), ok: true)
      end
    when "tokens"
      usage_row(quest_id, boundary, tokens: 1_000_001)
    when "spend"
      usage_row(quest_id, boundary, cost: BigDecimal("1.01"))
    when "phases"
      conn[:quests].where(id: quest_id)
                   .update(process_config: Sequel.lit("?::jsonb",
                                                      JSON.generate("quest.max_phases" => 1)))
    end
  end

  def rig_user_of(quest_id)
    conn[:quests].where(id: quest_id).get(:user_id)
  end

  def budget_cell(quest_id:, from:, stop:, theta:, boundary:, budget:, label:)
    terminus = nil
    conn.transaction(savepoint: true) do
      conn[:quests].where(id: quest_id).update(theta: theta, stop: stop)
      case budget
      when "web"
        user_id = conn[:quests].where(id: quest_id).get(:user_id)
        session_id = conn[:sessions].insert(user_id: user_id, quest_id: quest_id,
                                            phase_id: boundary, mode: "autonomous",
                                            driver: "orchestrator", model: "test-model")
        17.times do |i|
          conn[:tool_calls].insert(user_id: user_id, quest_id: quest_id, session_id: session_id,
                                   seq: i + 1, tool: "web_search", args: Sequel.lit("'{}'::jsonb"),
                                   result: Sequel.lit("'{}'::jsonb"), ok: true)
        end
      when "tokens"
        usage_row(quest_id, boundary, tokens: 1_000_001)
      when "spend"
        usage_row(quest_id, boundary, cost: BigDecimal("1.01"))
      when "phases"
        conn[:quests].where(id: quest_id)
                     .update(process_config: Sequel.lit("?::jsonb",
                                                        JSON.generate("quest.max_phases" => 1)))
      end

      config = @runner.send(:read_config, conn[:quests].where(id: quest_id).first)
      dry = @runner.preview_boundary(quest_id: quest_id, event: "phase_complete")
      ordinal = dry.dig(:transition, :ordinal)
      verdict = @runner.evaluate_boundary(
        quest: conn[:quests].where(id: quest_id).first,
        phase: conn[:phases].where(id: boundary).first,
        config: config,
        event: "phase_complete"
      )
      @cells += 1
      @matched_ordinals << ordinal

      flunk("#{label}: the boundary refused into remediate/stopped (#{verdict.inspect})") unless
        %i[entered paused].include?(verdict)

      marker = marker_of(boundary)
      if verdict == :entered
        minted = conn[:phases].where(quest_id: quest_id)
                    .order(Sequel.desc(:id)).first[:kind]
        assert_equal "synthesis", minted, "#{label}: a synthesis round is minted"
      else
        assert_equal "paused", conn[:quests].where(id: quest_id).get(:state), "#{label}: the pause"
      end
      terminus = [verdict, marker["route"], marker["rule_id"]]
      raise Sequel::Rollback
    end
    terminus
  end

  def usage_row(quest_id, phase_id, tokens: 0, cost: nil)
    user_id = conn[:quests].where(id: quest_id).get(:user_id)
    session_id = conn[:sessions].insert(user_id: user_id, quest_id: quest_id,
                                        phase_id: phase_id, mode: "autonomous",
                                        driver: "orchestrator", model: "test-model")
    conn[:usage_events].insert(user_id: user_id, quest_id: quest_id, phase_id: phase_id,
                               session_id: session_id, kind: "llm", model: "test-model",
                               input_tokens: tokens, output_tokens: 0, cache_read_tokens: 0,
                               cache_write_tokens: 0, cost_usd: cost)
  end

  # ── THE CONTROL: the same plants with no crossing are continuations ───

  def test_the_budget_controls_without_a_crossing_are_continuations
    BUDGET_FROMS.each do |from|
      user_id, quest_id, boundary, _atoms = mint_walker_quest(from, %w[FU])
      theta = THETAS.first
      conn.transaction(savepoint: true) do
        conn[:quests].where(id: quest_id).update(theta: theta, stop: "churn")
        dry = @runner.preview_boundary(quest_id: quest_id, event: "phase_complete")
        verdict = @runner.evaluate_boundary(
          quest: conn[:quests].where(id: quest_id).first,
          phase: conn[:phases].where(id: boundary).first,
          config: @runner.send(:read_config, conn[:quests].where(id: quest_id).first),
          event: "phase_complete"
        )
        @cells += 1
        assert_equal :entered, verdict, "control #{from}: no crossing is a continuation"
        minted = conn[:phases].where(quest_id: quest_id)
                    .order(Sequel.desc(:id)).first[:kind]
        if from == "decompose"
          # the filed need is itself a built signal, so the clean decompose
          # control hands off on θ; a crossing-free decompose with unbuilt
          # chapters would repeat — either continuation satisfies the control.
          assert_includes ["decompose", Kquest::Queries::Theta.new(conn: conn).band(theta).fetch(:kind)],
                          minted, "control decompose: the θ-free loop repeats or the θ hand-off fires"
        else
          assert_equal from, minted, "control #{from}: the repeat"
        end
        assert_empty marker_of(boundary), "control #{from}: the continuation is silent"
        raise Sequel::Rollback
      end
    end
  end

  # ── §S3.6(a) the LITERAL tripwire, over the seeded table ──────

  def test_no_terminus_row_names_theta_and_every_theta_row_targets_a_band
    rows = conn[:phase_transitions].order(:ordinal).to_a
    rows.each do |r|
      if %w[synthesis quest-done paused stopped].include?(r[:to_phase])
        refute_match(/quest_theta/, r[:guard],
                     "ordinal #{r[:ordinal]}: no terminus row names θ (the tripwire beside the proof)")
      end
      if r[:guard].include?("quest_theta")
        assert BANDS.key?(r[:to_phase]),
               "ordinal #{r[:ordinal]}: every row that names θ targets a band"
      end
      # I57 §S3.6(a)'s added tripwire: every `decompose` row that targets a
      # band carries `v_<target>_queue > 0` — a hand-off never targets an
      # empty band (the θ hand-offs' conjunct and the θ-free owed rows both
      # name the target's queue).
      next unless r[:from_phase] == "decompose" && BANDS.key?(r[:to_phase])

      assert_includes r[:guard], "#{BANDS.fetch(r[:to_phase])} > 0",
                      "ordinal #{r[:ordinal]}: a decompose row targeting #{r[:to_phase]} " \
                      "carries the target's queue conjunct"
    end
  end

  # ── §S3.6(b) the shadowed block is UNREACHABLE ────────────────────────

  def test_the_shadowed_block_and_the_retired_rows_never_fire
    # the three probes, per θ (I57 §S3.6b): (i) nothing owed + an unmined
    # source → the LIVE loop row 51 (I66 §G6: 47 +4); (ii) nothing owed, built
    # → the TERMINI 53–55, never a hand-off; (iii) owed + an unmined source →
    # a hand-off 45–49 (the finding's fix). Rows 57–60 (I66 §G6) never fire
    # in ANY walked cell.
    THETAS.each do |theta|
      # probe (i): nothing owed + an unmined source → the LIVE loop row
      user_id, quest_id, boundary, _atoms = mint_walker_quest("decompose", [], build: :clean)
      OrchestratorFixtures.mint_source(conn, user_id: user_id, quest_id: quest_id,
                                       snapshot: "unmined probe bytes")
      conn.transaction(savepoint: true) do
        conn[:quests].where(id: quest_id).update(theta: theta, stop: "churn")
        dry = @runner.preview_boundary(quest_id: quest_id, event: "phase_complete")
        ordinal = dry.dig(:transition, :ordinal)
        @matched_ordinals << ordinal
        assert_equal [51, "counter-exit", "decompose"],
                     [ordinal, conn[:phase_transitions].where(ordinal: ordinal).get(:phase_kind_exit),
                      dry.dig(:transition, :to_phase)],
                     "θ=#{theta}: work remaining loops the build through the LIVE loop row 51 (I66 §G6: 47 +4)"
        refute SHADOWED_ORDINALS.cover?(ordinal), "θ=#{theta}: the shadowed block never fires"
        verdict = @runner.evaluate_boundary(
          quest: conn[:quests].where(id: quest_id).first,
          phase: conn[:phases].where(id: boundary).first,
          config: @runner.send(:read_config, conn[:quests].where(id: quest_id).first),
          event: "phase_complete")
        assert_equal :entered, verdict
        assert_equal "decompose", conn[:phases].where(quest_id: quest_id)
                                     .order(Sequel.desc(:id)).first[:kind]
        @cells += 1
        raise Sequel::Rollback
      end
      # probe (ii): nothing owed, the build done → the termini, never a hand-off
      user_id, quest_id, boundary, _atoms = mint_walker_quest("decompose", [], build: :clean)
      %w[scope-complete churn].each do |stop|
        conn.transaction(savepoint: true) do
          conn[:quests].where(id: quest_id).update(theta: theta, stop: stop)
          dry = @runner.preview_boundary(quest_id: quest_id, event: "phase_complete")
          ordinal = dry.dig(:transition, :ordinal)
          row = conn[:phase_transitions].where(ordinal: ordinal).first
          @matched_ordinals << ordinal
          assert_includes %w[queue-drained-exit map-empty-exit], row[:phase_kind_exit],
                          "θ=#{theta} #{stop}: nothing owed and built reaches a TERMINUS"
          refute_equal "autonomy-handoff", row[:phase_kind_exit],
                       "θ=#{theta} #{stop}: the base's probe expected a hand-off here — I57 routes to the termini"
          assert_operator ordinal, :>, 52, "θ=#{theta} #{stop}: the terminus row is 53–55 (I66 §G6: 49–51 +4), never a hand-off"
          refute SHADOWED_ORDINALS.cover?(ordinal), "θ=#{theta}: the shadowed block never fires"
          @cells += 1
          raise Sequel::Rollback
        end
      end
      # probe (iii): owed + an unmined source → a hand-off (40–45) — the finding's fix
      user_id, quest_id, boundary, _atoms = mint_walker_quest("decompose", %w[FU])
      OrchestratorFixtures.mint_source(conn, user_id: user_id, quest_id: quest_id,
                                       snapshot: "unmined owed-probe bytes")
      conn.transaction(savepoint: true) do
        conn[:quests].where(id: quest_id).update(theta: theta, stop: "churn")
        dry = @runner.preview_boundary(quest_id: quest_id, event: "phase_complete")
        ordinal = dry.dig(:transition, :ordinal)
        row = conn[:phase_transitions].where(ordinal: ordinal).first
        @matched_ordinals << ordinal
        assert_equal "autonomy-handoff", row[:phase_kind_exit],
                     "θ=#{theta}: owed + unmined hands off — the base's probe expected the loop row here"
        assert_equal Kquest::Queries::Theta.new(conn: conn).band(theta).fetch(:kind),
                     row[:to_phase], "θ=#{theta}: the band θ selects"
        assert_operator ordinal, :<=, 49, "θ=#{theta}: the hand-off rows are 45–49 (I66 §G6: 40–45, the explore one deleted)"
        refute SHADOWED_ORDINALS.cover?(ordinal), "θ=#{theta}: the shadowed block never fires"
        @cells += 1
        raise Sequel::Rollback
      end
    end

    # this test's own matched ordinals: the shadowed block never fired here.
    assert_operator @matched_ordinals.compact.size, :>=, 12, "the probes matched real rows"
    bad = @matched_ordinals.compact.select { |o| SHADOWED_ORDINALS.cover?(o) }
    assert_empty bad, "the shadowed block (57–60, I66 §G6) fired: #{bad.inspect}"
  end
end

Minitest.after_run do
  puts "STOP_DIAL_WALKER_OK"
  puts "BUILD_YIELD_WALKER_OK"
end
