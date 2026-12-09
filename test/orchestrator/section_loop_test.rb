# frozen_string_literal: true

require "json"
require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/identity_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/engine/session_supervisor"

# THE LOOP THROUGH THE REAL RUNNER (I64 `section-review`, AC6/AC7): the REAL
# `PhaseRunner#evaluate_boundary` over the REAL seeded rows — entry (the arm
# at the mint), the first defect round, the recheck's superseding, accept
# (next section / the quest-level return), the cap round's ledgered pause
# with its pending revise, the resume, totality, the stale re-arm, the cap's
# default and its totality over a bad override, and no completion without a
# verdict. A rolled-back transaction per MINTED PHASE is impossible here —
# the loop walks REAL mints ACROSS steps — so every step COMMITS and the
# teardown sweeps the tenancy by user (the loop's proofs plant verdicts and
# script turns; the cap N is a seeded value read LOW — the loop WAITS for
# nothing: no sleep, no retry, no deadline test).
class SectionLoopTest < Minitest::Test
  non_transactional! "the loop walks real mints across steps; cleanup by user in teardown"

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @stderr = StringIO.new
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      publisher: nil, stderr: @stderr
    )
    @user_ids = []
  end

  def teardown
    @user_ids.each { |uid| OrchestratorFixtures.cleanup(conn, user_id: uid) }
  end

  # ── the rig ───────────────────────────────────────────────────────────

  def mint_loop_quest(process_config: {})
    user_id = conn[:users].insert(handle: "gh-#{SecureRandom.hex(6)}",
                                  github_uid: SecureRandom.uuid,
                                  username: "s#{SecureRandom.hex(6)}",
                                  name: "Loop fixture", created_at: Time.now)
    @user_ids << user_id
    quest_id = conn[:quests].insert(
      user_id: user_id, topic: "the loop quest", state: "active",
      handle: IdentityFixtures.handle(:quest), web_call_budget: 16,
      token_budget: 1_000_000, spend_budget_usd: BigDecimal("1.0"),
      process_config: Sequel.lit("?::jsonb", JSON.generate(process_config)),
      model_config: Sequel.lit("'{}'::jsonb")
    )
    chapter = conn[:chapters].insert(user_id: user_id, quest_id: quest_id,
                                     position: 1, title: "the loop chapter",
                                     state: "active", source: "loop")
    2.times do |i|
      conn[:frontier_entries].insert(
        user_id: user_id, quest_id: quest_id, need: "loop question #{i + 1}",
        uncertainty: 3, relevance: 3, state: "open",
        spawned_by_phase_id: mint_phase(user_id, quest_id, "synthesis"),
        chapter_id: chapter, chapter_set_by: "model",
        opened_at: Time.now - (50 - i)
      )
    end
    [user_id, quest_id]
  end

  def mint_phase(user_id, quest_id, kind, result: nil, state: "complete")
    round = conn[:phases].where(quest_id: quest_id, kind: kind).count + 1
    conn[:phases].insert(
      user_id: user_id, quest_id: quest_id, kind: kind, round_no: round,
      attempt_no: 1, state: state, started_at: Time.now - 60,
      ended_at: state == "complete" ? Time.now - 30 : nil,
      created_at: Time.now - 60,
      result: result ? Sequel.lit("?::jsonb", JSON.generate(result)) : nil
    )
  end

  def question_id_at(quest_id, index)
    conn[:frontier_entries].where(quest_id: quest_id, state: "open")
                           .order(:opened_at).to_a[index][:id]
  end

  def draft(quest_id, address_index, deliverable)
    user_id = conn[:quests].where(id: quest_id).get(:user_id)
    conn[:section_drafts].insert(
      user_id: user_id, quest_id: quest_id,
      section_question_id: question_id_at(quest_id, address_index),
      deliverable: deliverable, revision: 1
    )
    draft_row(quest_id, address_index)
  end

  def draft_row(quest_id, address_index)
    conn[:section_drafts].where(quest_id: quest_id,
                                section_question_id: question_id_at(quest_id, address_index)).first
  end

  def address_of(index) = index.zero? ? "1.1" : "1.2"

  # The minted phase's attempt COMPLETES before its boundary (the real
  # lifecycle: the session runs, then the boundary reads the complete row —
  # a parity snapshot may only land past start, ck_phases_snapshots_only_
  # after_start).
  def complete_phase!(phase_id)
    conn[:phases].where(id: phase_id).update(state: "complete",
                                             started_at: Time.now - 10,
                                             ended_at: Time.now - 5)
  end

  def stage_source(quest_id)
    user_id = conn[:quests].where(id: quest_id).get(:user_id)
    snapshot = "a" * 64
    urn = "kb:src:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10]
    sha = Digest::SHA256.hexdigest(snapshot)
    Kquest::BlobUploader.store(StringIO.new(snapshot), kind: :snapshot, user: user_id,
                               source_urn: urn)
    source_id = conn[:sources].insert(
      user_id: user_id, url: "https://example.test/#{urn}",
      canonical_url: "https://example.test/#{urn}", urn: urn, title: "loop source",
      role: "citable", fetched_at: Time.now, snapshot_sha256: sha, raw_sha256: sha,
      snapshot_byte_count: snapshot.bytesize
    )
    conn[:quest_sources].insert(quest_id: quest_id, source_id: source_id, user_id: user_id,
                                added_at: Time.now - 30)
    source_id
  end

  # A settled (terminal, anchored) claim on the source — the warrant the
  # arm reads (ClaimGrade: terminal + one channel = established).
  def anchor_warrant!(quest_id, source_id)
    user_id = conn[:quests].where(id: quest_id).get(:user_id)
    seq = (conn[:claims].where(quest_id: quest_id).max(:quest_seq) || 0) + 1
    text = "loop warrant claim ##{seq}"
    canonical = text.gsub(/[ \t\n\r\f\v]+/, " ").strip.unicode_normalize(:nfc)
    urn = "kb:claim:" + Kquest::Pipeline::Base58.encode(Digest::SHA256.digest(quest_id + canonical))[0, 10]
    claim_id = conn[:claims].insert(user_id: user_id, quest_id: quest_id, quest_seq: seq,
                                    text: text, urn: urn,
                                    terminal_type: "primary-empirical",
                                    terminal_basis: "loop fixture")
    evidence_id = conn[:evidence].insert(user_id: user_id, quest_id: quest_id,
                                         source_id: source_id, reading: "the reading",
                                         byte_start: 8, byte_end: 16, snapshot_byte_count: 64)
    conn[:evidence_edges].insert(user_id: user_id, quest_id: quest_id,
                                 evidence_id: evidence_id, relation: "supports",
                                 claim_id: claim_id, position: 1)
    claim_id
  end

  def scope_state(phase_id, address:, row:, mechanical:, verdicts: {}, verdict: nil,
                  verdict_section: nil)
    state = {section: address, draft_row_id: row[:id], draft_revision: row[:revision],
             mechanical: mechanical, verdicts: verdicts}
    state[:verdict] = verdict if verdict
    state[:verdict_section] = verdict_section if verdict_section
    conn[:phases].where(id: phase_id).update(
      result: Sequel.lit("coalesce(result, '{}'::jsonb) || ?::jsonb",
                         JSON.generate("section_review" => state))
    )
  end

  def record_defects!(phase_id, address, row, kinds)
    phase = conn[:phases].where(id: phase_id).first
    kinds.each do |kind|
      conn[:section_defects].insert(
        user_id: phase[:user_id], quest_id: phase[:quest_id],
        section_draft_id: row[:id], draft_revision: row[:revision],
        kind: kind, text: "the #{kind} defect", raised_by_phase_id: phase_id,
        raised_by: "model"
      )
    end
    state = JSON.parse(conn[:phases].where(id: phase_id).get(Sequel.lit("result::text")))
                .fetch("section_review", {})
    verdicts = (state["verdicts"] || {}).merge(address => "defects")
    scope_state(phase_id, address: address, row: row,
                mechanical: state["mechanical"] || [], verdicts: verdicts,
                verdict: "defects", verdict_section: address)
  end

  def record_accept!(phase_id, address, row)
    conn[:section_drafts].where(id: row[:id]).update(accepted_at: Sequel.lit("now()"))
    state = JSON.parse(conn[:phases].where(id: phase_id).get(Sequel.lit("result::text")))
                .fetch("section_review", {})
    verdicts = (state["verdicts"] || {}).merge(address => "accept")
    scope_state(phase_id, address: address, row: row,
                mechanical: state["mechanical"] || [], verdicts: verdicts,
                verdict: "accept", verdict_section: address)
  end

  # The LEVEL accept (I65 §S2.3/L7 — the record the tool writes through the
  # harness; planted here byte-for-byte): verdict + verdict_level on the
  # level's phase row, NO section write.
  def record_level_accept!(phase_id, level, chapter)
    state = JSON.parse(conn[:phases].where(id: phase_id).get(Sequel.lit("result::text")))
                .fetch("section_review", {})
    state["verdict"] = "accept"
    state["verdict_level"] = level
    conn[:phases].where(id: phase_id).update(
      result: Sequel.lit("?::jsonb", JSON.generate("section_review" => state))
    )
  end

  def config_for(quest_id)
    quest = conn[:quests].where(id: quest_id).first
    {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
     process: quest.fetch(:process_config) || {}, model_config: {},
     stop_rules: conn[:stop_rules].order(:rule_id).to_a}
  end

  # The boundary ACT: evaluate over the REAL rows and read the outcome back
  # — [verdict, matched_row, newest_phase]. The read-back names every
  # differing key path (E34), never two blobs.
  def run_boundary!(quest_id, phase_id)
    quest = conn[:quests].where(id: quest_id).first
    phase = conn[:phases].where(id: phase_id).first
    config = config_for(quest_id)
    # the boundary reader's OWN match (evaluate composes the same read) —
    # never latest_phase, which a pending mint outranks
    read = @runner.send(:boundary_read, quest: quest, phase: phase, config: config,
                        event: "phase_complete", session_id: nil)
    matched = read[:matched_row]
    verdict = @runner.evaluate_boundary(quest: quest, phase: phase,
                                        config: config, event: "phase_complete")
    newest = conn[:phases].where(quest_id: quest_id)
                          .order(Sequel.desc(:created_at), Sequel.desc(:round_no)).first
    [verdict, matched, newest]
  end

  def assert_exit(expected_label, matched, context)
    got = matched ? matched[:phase_kind_exit] : "NO ROW (the loud fallback)"
    assert_equal expected_label, got,
                 "#{context}: the matched row is ordinal #{matched ? matched[:ordinal] : '—'} " \
                 "exit #{got}, expected #{expected_label}"
  end

  def assert_scope(newest, key, expected, context)
    # read as TEXT and JSON-parse (the jsonb→ruby typing varies by connection)
    text = conn[:phases].where(id: newest[:id]).get(Sequel.lit("result::text"))
    state = text && JSON.parse(text)["section_review"]
    assert_equal expected, state && state[key],
                 "#{context}: the newest phase's result.section_review.#{key} differs " \
                 "(got #{state ? state[key].inspect : 'nil'})"
  end

  def newest_note(quest_id)
    conn[:quest_lifecycle_events].where(quest_id: quest_id)
                                 .order(Sequel.desc(:occurred_at)).first&.fetch(:note)
  end

  # The phase's section_review state (the judge's probe idiom — read as
  # TEXT and JSON-parsed; the jsonb→ruby typing varies by connection).
  def state_of(phase_id)
    text = conn[:phases].where(id: phase_id).get(Sequel.lit("result::text"))
    text && JSON.parse(text)["section_review"]
  end

  # The landed resume door's transition (paused → active, ONE ledgered row —
  # console_resume's own shape; the raise is the door's process_config).
  def resume!(quest_id)
    quest = conn[:quests].where(id: quest_id).for_update.first
    conn[:quests].where(id: quest_id).update(state: "active")
    conn[:quest_lifecycle_events].insert(
      user_id: quest[:user_id], quest_id: quest_id, from_state: "paused",
      to_state: "active", actor: "operator", occurred_at: Time.now,
      note: "console resume — paused → active (the ledgered door)"
    )
  end

  # ── AC6 (a): ENTRY ────────────────────────────────────────────────────

  def test_entry_mints_a_scoped_review_and_runs_the_arm
    user_id, quest_id = mint_loop_quest
    source_id = stage_source(quest_id)
    draft(quest_id, 0, "alpha claims a thing[^7] and beta claims another[^9].")
    phase_id = mint_phase(user_id, quest_id, "synthesis")

    verdict, matched, newest = run_boundary!(quest_id, phase_id)

    assert_equal :entered, verdict
    assert_exit("section-review-enter", matched, "entry")
    assert_equal "verification", newest[:kind]
    assert_scope(newest, "section", "1.1", "entry (outline order — the first owed)")
    assert_scope(newest, "draft_revision", 1, "entry")
    rows = conn[:section_defects].where(raised_by_phase_id: newest[:id], raised_by: "machine")
    assert_equal 2, rows.count, "EXACTLY two machine citation rows stand at the mint"
    assert_equal(%w[citation citation], rows.order(:created_at, :id).map { |r| r[:kind] })
  end

  def test_entry_with_nothing_drafting_takes_the_landed_citation_coverage_row
    user_id, quest_id = mint_loop_quest
    source_id = stage_source(quest_id)
    phase_id = mint_phase(user_id, quest_id, "synthesis")
    # a standing bound version whose citation resolves (the landed row's
    # precondition — citation_coverage)
    session_id = conn[:sessions].insert(
      user_id: user_id, quest_id: quest_id, phase_id: phase_id, mode: "autonomous",
      driver: "orchestrator", model: "loop-model",
      transcript_blob_key: "sessions/#{SecureRandom.uuid}/transcript.jsonl",
      started_at: Time.now - 30
    )
    version_id = conn[:report_versions].insert(
      id: IdentityFixtures.handle(:report), # report_versions.id IS the handle
      user_id: user_id, quest_id: quest_id, version_seq: 1, standing: true,
      synthesis_phase_id: phase_id, synthesis_phase_kind: "synthesis",
      created_session_id: session_id, model: "loop-model",
      body_blob_key: IdentityFixtures.body_key(conn, quest_id: quest_id,
                                               report_handle: IdentityFixtures.handle(:report),
                                               version_seq: 1),
      body_sha256: Digest::SHA256.hexdigest("the body"),
      quest_fingerprint: Digest::SHA256.hexdigest("fingerprint"),
      bound_at: Time.now, binding_pass: "loop-fixture"
    )
    conn[:report_citations].insert(
      id: SecureRandom.uuid,
      user_id: user_id, quest_id: quest_id, report_version_id: version_id,
      source_id: source_id, ordinal: 1, imported: false
    )

    verdict, matched, = run_boundary!(quest_id, phase_id)

    assert_equal :entered, verdict
    assert_exit("citation-coverage-exit", matched, "nothing drafted — the landed row byte-identical")
  end

  # ── AC6 (b): the first defect round ─────────────────────────────────

  def test_the_first_defect_round_routes_a_scoped_revise
    user_id, quest_id = mint_loop_quest
    draft(quest_id, 0, "the drafted prose.")
    review_id = mint_phase(user_id, quest_id, "verification",
                           result: {verification: {clean: true}})
    row = draft_row(quest_id, 0)
    scope_state(review_id, address: "1.1", row: row, mechanical: [])
    record_defects!(review_id, "1.1", row, %w[prose])

    verdict, matched, newest = run_boundary!(quest_id, review_id)

    assert_equal :entered, verdict
    assert_exit("section-revise", matched, "streak 1 < 3")
    assert_equal "synthesis", newest[:kind]
    assert_scope(newest, "section", "1.1", "the SAME section")
  end

  # ── AC6 (c): the recheck supersedes the old list ─────────────────────

  def test_the_recheck_supersedes_the_old_list
    user_id, quest_id = mint_loop_quest
    source_id = stage_source(quest_id)
    row = draft(quest_id, 0, "alpha claims a thing[^7] and beta claims another[^9].")
    review_id = mint_phase(user_id, quest_id, "verification")
    scope_state(review_id, address: "1.1", row: row, mechanical:
      [{kind: "citation", text: "[^7] does not resolve"},
       {kind: "citation", text: "[^9] does not resolve"}])
    %w[citation citation].each do |kind|
      conn[:section_defects].insert(
        user_id: user_id, quest_id: quest_id, section_draft_id: row[:id],
        draft_revision: row[:revision], kind: kind, text: "unresolved",
        raised_by_phase_id: review_id, raised_by: "machine"
      )
    end
    record_defects!(review_id, "1.1", row, %w[prose])
    verdict, = run_boundary!(quest_id, review_id)
    assert_equal :entered, verdict
    revise_id = conn[:phases].where(quest_id: quest_id, kind: "synthesis")
                             .order(Sequel.desc(:id)).first[:id]
    complete_phase!(revise_id)
    # the REVISE lands: revision 2, the prose cites the staged source whose
    # settled claim warrants it (the fresh arm reads clean)
    anchor_warrant!(quest_id, source_id)
    conn[:section_drafts].where(id: row[:id]).update(
      revision: 2, deliverable: "the staged source is cited[^1] and settles.",
      updated_at: Time.now
    )

    verdict, matched, newest = run_boundary!(quest_id, revise_id)

    assert_equal :entered, verdict
    assert_exit("section-review-recheck", matched, "the revise returns to review")
    assert_equal "verification", newest[:kind]
    assert_scope(newest, "section", "1.1", "recheck")
    assert_scope(newest, "draft_revision", 2, "recheck arms at the CURRENT revision")
    assert_scope(newest, "mechanical", [], "the draft is clean now — nothing recorded")
    old = conn[:section_defects].where(section_draft_id: row[:id])
    assert_equal 3, old.count, "the old rows remain AS SUPERSEDED, never deleted"
    old.each do |r|
      refute_nil r[:resolved_at]
      assert_equal "superseded", r[:resolution]
    end
    assert_equal 0, conn[:section_defects].where(section_draft_id: row[:id], resolved_at: nil).count,
                 "the open list is empty — the current revision's list (D2)"
  end

  # ── AC6 (d): accept — the next section, or the quest level ───────────

  def test_accept_moves_to_the_next_section_or_returns_to_the_quest_level
    user_id, quest_id = mint_loop_quest
    draft(quest_id, 0, "the first section's prose.")
    draft(quest_id, 1, "the second section's prose.")
    review_id = mint_phase(user_id, quest_id, "verification")
    row = draft_row(quest_id, 0)
    scope_state(review_id, address: "1.1", row: row, mechanical: [])
    record_accept!(review_id, "1.1", row)

    verdict, matched, newest = run_boundary!(quest_id, review_id)

    assert_equal :entered, verdict
    assert_exit("section-review-return", matched, "another section owed a review")
    assert_equal "verification", newest[:kind]
    assert_scope(newest, "section", "1.2", "the NEXT section in outline order")

    # with NONE owed: the quest-level UNSCOPED verification (no scope key),
    # whose own completion takes the landed verification_clean → quest-done
    # row.
    conn[:section_drafts].where(id: draft_row(quest_id, 1)[:id]).delete
    clear_id = mint_phase(user_id, quest_id, "verification",
                          result: {verification: {clean: true}})
    verdict, matched, = run_boundary!(quest_id, clear_id)

    assert_equal :quest_done, verdict, "the landed quest-level completion"
    assert_exit("verification-terminal", matched, "the landed row byte-identical")
    assert_equal "complete", conn[:quests].where(id: quest_id).get(:state)
  end

  # ── AC6 (e): the cap — the ledgered pause with its pending revise ────

  def test_the_cap_round_pauses_with_the_ledgered_note_and_a_pending_revise
    user_id, quest_id = mint_loop_quest
    row = draft(quest_id, 0, "the drafted prose.")
    3.times do |round|
      review_id = mint_phase(user_id, quest_id, "verification")
      scope_state(review_id, address: "1.1", row: row, mechanical: [])
      record_defects!(review_id, "1.1", row, round.zero? ? %w[rival] : %w[prose])
      verdict, matched, newest = run_boundary!(quest_id, review_id)
      if round < 2
        assert_equal :entered, verdict, "streak #{round + 1} < 3 routes the revise"
        next
      end
      assert_equal :paused, verdict, "streak 3 = the cap"
      assert_exit("section-escalate", matched, "the cap round")
      assert_equal "paused", conn[:quests].where(id: quest_id).get(:state)
      note = newest_note(quest_id)
      assert note.start_with?("PROCESS_STOP: section-escalate at phase 3 (verification) — " \
                              "SECTION_ESCALATE: section 1.1"),
             "the loud note's head: #{note&.slice(0, 90).inspect}"
      assert_includes note,
                      "reached 3 consecutive defect rounds (cap 3) with 3 open defects: " \
                      "rival ×1, prose ×2",
                      "the note names the open count and the kinds: #{note&.include?('3 open defects')}"
      assert note.end_with?(" — route: section-escalate"), "the route tail"
      # the pending scoped synthesis minted BEFORE the pause
      pending = conn[:phases].where(quest_id: quest_id, kind: "synthesis", state: "pending")
                             .order(Sequel.desc(:id)).first
      refute_nil pending, "the next revise is minted and waits"
      pending_text = conn[:phases].where(id: pending[:id]).get(Sequel.lit("result::text"))
      state = pending_text && JSON.parse(pending_text)["section_review"]
      assert_equal "1.1", state["section"], "the pending revise is scoped to the SAME section"
    end
  end

  # ── AC6 (f): resume — one more round per resume ──────────────────────

  def test_the_resume_runs_the_pending_revise_and_a_further_defect_pauses_again
    user_id, quest_id = mint_loop_quest
    row = draft(quest_id, 0, "the drafted prose.")
    3.times do |round|
      review_id = mint_phase(user_id, quest_id, "verification")
      scope_state(review_id, address: "1.1", row: row, mechanical: [])
      record_defects!(review_id, "1.1", row, %w[prose])
      verdict, = run_boundary!(quest_id, review_id)
      assert_equal(round < 2 ? :entered : :paused, verdict)
    end
    resume!(quest_id) # the landed door's paused → active
    pending = conn[:phases].where(quest_id: quest_id, kind: "synthesis", state: "pending")
                           .order(Sequel.desc(:id)).first
    assert_equal "pending", pending[:state]

    # the pending revise completes and re-arms a scoped verification
    complete_phase!(pending[:id])
    conn[:section_drafts].where(id: row[:id]).update(revision: 5, deliverable: "revise 4",
                                                     updated_at: Time.now)
    verdict, matched, newest = run_boundary!(quest_id, pending[:id])
    assert_equal :entered, verdict
    assert_exit("section-review-recheck", matched, "the resume's revise re-arms")
    assert_equal "verification", newest[:kind]
    assert_scope(newest, "draft_revision", 5, "re-armed at the resumed revision")

    # a further defects (streak 4) pauses again — one more round per resume
    fresh = conn[:phases].where(id: newest[:id]).first
    complete_phase!(fresh[:id])
    record_defects!(fresh[:id], "1.1", draft_row(quest_id, 0), %w[prose])
    verdict, matched, = run_boundary!(quest_id, fresh[:id])
    assert_equal :paused, verdict, "streak 4 ≥ cap — paused again"
    assert_exit("section-escalate", matched, "the second ledgered pause")
    assert_equal "paused", conn[:quests].where(id: quest_id).get(:state)
  end

  # ── AC6 (g): totality — an open list never skips the loop ────────────

  def test_an_open_list_never_skips_the_loop
    user_id, quest_id = mint_loop_quest
    row = draft(quest_id, 0, "the drafted prose.")
    # an open CURRENT-revision machine list with no pending round (D-T case 3)
    conn[:section_defects].insert(
      user_id: user_id, quest_id: quest_id, section_draft_id: row[:id],
      draft_revision: row[:revision], kind: "warrant", text: "unwarranted",
      raised_by_phase_id: mint_phase(user_id, quest_id, "verification"),
      raised_by: "machine"
    )
    synthesis_id = mint_phase(user_id, quest_id, "synthesis")

    verdict, matched, newest = run_boundary!(quest_id, synthesis_id)

    assert_equal :entered, verdict
    assert_exit("section-revise-reenter", matched, "an open CURRENT-revision list owes a revise")
    assert_equal "synthesis", newest[:kind]
    assert_scope(newest, "section", "1.1", "totality: the first owed revise")
  end

  # ── AC6 (h): a stale draft re-arms ────────────────────────────────────

  def test_a_stale_draft_re_arms
    user_id, quest_id = mint_loop_quest
    row = draft(quest_id, 0, "the prose the arm read.")
    review_id = mint_phase(user_id, quest_id, "verification")
    scope_state(review_id, address: "1.1", row: row, mechanical: [])
    # the draft MOVED after the arm (revision 2)
    conn[:section_drafts].where(id: row[:id]).update(revision: 2, deliverable: "the new prose",
                                                     updated_at: Time.now)

    verdict, matched, newest = run_boundary!(quest_id, review_id)

    assert_equal :entered, verdict
    assert_exit("section-review-rearm", matched, "the scoped draft moved after the arm")
    assert_equal "verification", newest[:kind]
    assert_scope(newest, "draft_revision", 2, "re-armed at the new revision")
    assert_equal 0, conn[:section_defects].where(resolved_at: nil).count,
                 "the stale list is superseded by the fresh arm"
  end

  # ── AC6 (i)/AC7: the cap's home, its default, its totality ────────────

  def test_the_cap_reads_three_by_default_and_is_total_over_a_bad_override
    user_id, quest_id = mint_loop_quest
    values = ->(process_config) do
      quest = conn[:quests].where(id: quest_id).first
      if process_config
        conn[:quests].where(id: quest_id).update(
          process_config: Sequel.lit("?::jsonb", JSON.generate(process_config))
        )
      end
      Kquest::Orchestrator::GuardValues.new(
        conn: conn, quest: conn[:quests].where(id: quest_id).first, phase: nil,
        config: config_for(quest_id), session_id: nil, watcher: nil
      ).value("quest.section_review_max_rounds")
    end
    seeded = conn[:tool_config].where(key: "quest.section_review_max_rounds").first
    refute_nil seeded, "the seeded row beside remediate's"
    assert_equal 3, seeded[:num_value]
    assert_equal 3, values.call(nil), "the default (the seeded row)"
    assert_equal 3, values.call("quest.section_review_max_rounds" => 0),
                 "TOTAL over a bad override (0 reads the default)"
    assert_equal 3, values.call("quest.section_review_max_rounds" => "x"),
                 "TOTAL over a bad override (a non-Integer reads the default)"
    assert_equal 5, values.call("quest.section_review_max_rounds" => 5),
                 "a real raise wins"
    assert_equal 3, Kquest::Orchestrator::GuardValues::SECTION_REVIEW_MAX_ROUNDS_DEFAULT,
                 "the code fallback mirrors the row"
    assert_equal 3, Kquest::Queries::SectionDrafts::SECTION_REVIEW_MAX_ROUNDS_DEFAULT,
                 "the constant's ONE home is the reader"
  end

  # ── AC6 (j): no verdict, no completion ───────────────────────────────

  def test_a_scoped_review_without_a_verdict_cannot_complete
    user_id, quest_id = mint_loop_quest
    row = draft(quest_id, 0, "the drafted prose.")
    review_id = mint_phase(user_id, quest_id, "verification")
    scope_state(review_id, address: "1.1", row: row, mechanical: [])
    phase = conn[:phases].where(id: review_id).first

    err = assert_raises(Kquest::Engine::Error) do
      @runner.send(:mark_phase!, phase, state: "complete")
    end
    assert_includes err.message, "the scoped round's verdict on section 1.1",
                    "the raise names the missing verdict"

    # with a verdict it completes
    record_defects!(review_id, "1.1", row, %w[prose])
    fresh = conn[:phases].where(id: review_id).first
    @runner.send(:mark_phase!, fresh, state: "complete")
    assert_equal "complete", conn[:phases].where(id: review_id).get(:state)
  end

  # ── I64 F1 REPAIR — the off-task verdict inside a scoped round ──────

  # The off-task verdict, planted in the tool's OWN shape (record_verdict!):
  # the verdicts map gains the address, the model rows stand against the
  # CURRENT revision, the ROUND's own verdict is untouched (D7 — the tool's
  # refusals are NOT changed; §S2.4 arm (5) admits "another section").
  def plant_offtask!(quest_id, phase_id, row, address, kinds)
    phase = conn[:phases].where(id: phase_id).first
    kinds.each do |kind|
      conn[:section_defects].insert(
        user_id: phase[:user_id], quest_id: quest_id, section_draft_id: row[:id],
        draft_revision: row[:revision], kind: kind, text: "the off-task #{kind}",
        raised_by_phase_id: phase_id, raised_by: "model"
      )
    end
    state = JSON.parse(conn[:phases].where(id: phase_id).get(Sequel.lit("result::text")))
                .fetch("section_review", {})
    verdicts = (state["verdicts"] || {}).merge(address => "defects")
    scope_state(phase_id, address: state["section"],
                row: conn[:section_drafts].where(id: state["draft_row_id"]).first,
                mechanical: state["mechanical"] || [], verdicts: verdicts)
  end

  # A COMPLETED verification round carrying an off-task defects verdict on
  # 1.2 (one verdict, one round — D7; the widened reader counts it for 1.2).
  def plant_offtask_round(user_id, quest_id, row2)
    pid = mint_phase(user_id, quest_id, "verification")
    scope_state(pid, address: "1.1", row: draft_row(quest_id, 0), mechanical: [],
                verdicts: {"1.2" => "defects"})
    row2
  end

  # A standing bound version whose citation resolves (the landed
  # citation-coverage row's precondition — the landed entry test's shape).
  def plant_bound_version!(user_id, quest_id, source_id)
    phase_id = conn[:phases].where(quest_id: quest_id, kind: "synthesis")
                            .order(Sequel.desc(:id)).first[:id]
    session_id = conn[:sessions].insert(
      user_id: user_id, quest_id: quest_id, phase_id: phase_id, mode: "autonomous",
      driver: "orchestrator", model: "loop-model",
      transcript_blob_key: "sessions/#{SecureRandom.uuid}/transcript.jsonl",
      started_at: Time.now - 30
    )
    handle = IdentityFixtures.handle(:report)
    version_id = conn[:report_versions].insert(
      id: handle,
      user_id: user_id, quest_id: quest_id, version_seq: 1, standing: true,
      synthesis_phase_id: phase_id, synthesis_phase_kind: "synthesis",
      created_session_id: session_id, model: "loop-model",
      body_blob_key: IdentityFixtures.body_key(conn, quest_id: quest_id,
                                               report_handle: handle, version_seq: 1),
      body_sha256: Digest::SHA256.hexdigest("the body"),
      quest_fingerprint: Digest::SHA256.hexdigest("fingerprint"),
      bound_at: Time.now, binding_pass: "loop-fixture"
    )
    conn[:report_citations].insert(
      id: SecureRandom.uuid,
      user_id: user_id, quest_id: quest_id, report_version_id: version_id,
      source_id: source_id, ordinal: 1, imported: false
    )
  end

  def test_an_offtask_defects_verdict_never_skips_the_loop
    user_id, quest_id = mint_loop_quest
    stage_source(quest_id)
    anchor_warrant!(quest_id, conn[:quest_sources].where(quest_id: quest_id).first[:source_id])
    row1 = draft(quest_id, 0, "section one cites the staged source[^1] and stands.")
    row2 = draft(quest_id, 1, "section two cites the staged source[^1] and stands.")
    review_id = mint_phase(user_id, quest_id, "verification")
    scope_state(review_id, address: "1.1", row: row1, mechanical: [])
    plant_offtask!(quest_id, review_id, row2, "1.2", %w[prose])

    # 1.1 is accepted; the boundary's decision must serve 1.2, never the
    # quest-level round
    record_accept!(review_id, "1.1", row1)
    verdict, matched, newest = run_boundary!(quest_id, review_id)

    assert_equal :entered, verdict
    assert_equal "section-review-return", matched[:phase_kind_exit],
                 "the frozen row matched at the scoped accept (table data)"
    assert_equal "synthesis", newest[:kind],
                 "the DECISION is a revise of another section: the scoped synthesis mint — " \
                 "never a re-review, never the unscoped quest-level round"
    assert_equal "1.2", state_of(newest[:id])["section"]
    assert_equal "active", conn[:quests].where(id: quest_id).get(:state),
                 "the quest cannot reach quest-done while an open current-revision list stands"
    assert_equal 1, Kquest::Queries::SectionDrafts.new(conn: conn)
                   .review_rounds(quest_id, "1.2"),
                   "the off-task verdict counts as 1.2's round (one verdict, one round — D7)"

    # the revise round's contract state carries the off-task row
    contract = Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: conn[:quests].where(id: quest_id).first,
      phase: conn[:phases].where(id: newest[:id]).first,
      session: {id: nil, user_id: user_id, quest_id: quest_id, phase_id: newest[:id],
                model: "loop-model", driver: "orchestrator"},
      config: {process: {}}
    )
    prompt = contract.assemble_context(0).fetch(:instructions)
    assert_includes prompt, "SECTION TO REVISE: 1.2"
    assert_includes prompt, "[prose] the off-task prose",
                    "the off-task model row is visible in the revise round's contract state"

    # driven on: the revise → the recheck (the list superseded) → accept 1.2
    # → section-review-return (nothing owed) → the unscoped quest-level round
    # → quest-done with NO open list
    complete_phase!(newest[:id])
    conn[:section_drafts].where(id: row2[:id]).update(
      revision: 2, deliverable: "section two now cites the staged source[^1] and stands.",
      updated_at: Time.now
    )
    verdict, matched, recheck = run_boundary!(quest_id, newest[:id])
    assert_equal "section-review-recheck", matched[:phase_kind_exit]
    assert_equal 0, conn[:section_defects].where(section_draft_id: row2[:id], resolved_at: nil).count,
                 "the fresh arm supersedes the off-task list (D2 — the stale rule applies to it as to any other)"

    complete_phase!(recheck[:id])
    record_accept!(recheck[:id], "1.2", draft_row(quest_id, 1))
    verdict, matched, quest_level = run_boundary!(quest_id, recheck[:id])
    assert_equal "section-review-return", matched[:phase_kind_exit]
    assert_equal "verification", quest_level[:kind]
    # I65 ladder-assembly §G6 re-aim (R7/D6): with BOTH sections accepted and
    # nothing owed to any section, the terminus pick mints the CHAPTER round
    # (the level carrier rides where the quest-level round stood — §S3), not
    # the unscoped quest-level round. The carrier: level chapter, chapter 1,
    # the two accepted sections assembled, section nil.
    carrier = state_of(quest_level[:id])
    assert_nil carrier["section"], "the level carrier has NO section scope"
    assert_equal "chapter", carrier["level"]
    assert_equal "1", carrier["chapter"]
    assert_equal %w[1.1 1.2], carrier["assembled"].map { |a| a["address"] }
    # the chapter round ends only with its verdict (AC2): record the level
    # accept, then chapter-next mints the REPORT round.
    record_level_accept!(quest_level[:id], "chapter", "1")
    complete_phase!(quest_level[:id])
    verdict, matched, report_round = run_boundary!(quest_id, quest_level[:id])
    assert_equal "chapter-next", matched[:phase_kind_exit]
    assert_equal "report", state_of(report_round[:id])["level"]

    record_level_accept!(report_round[:id], "report", nil)
    complete_phase!(report_round[:id])
    conn[:phases].where(id: report_round[:id]).update(
      result: Sequel.lit("coalesce(result, '{}'::jsonb) || '{\"verification\":{\"clean\":true}}'::jsonb")
    )
    verdict, matched, = run_boundary!(quest_id, report_round[:id])
    assert_equal :quest_done, verdict
    assert_equal "verification-terminal", matched[:phase_kind_exit]
    assert_equal "complete", conn[:quests].where(id: quest_id).get(:state)
    assert_equal 0, conn[:section_defects].where(quest_id: quest_id, resolved_at: nil).count,
                 "quest-done with NO open list"
  end

  def test_the_offtask_section_at_the_cap_pauses_with_its_own_note_and_the_resume_runs_one_more_round
    user_id, quest_id = mint_loop_quest
    stage_source(quest_id)
    anchor_warrant!(quest_id, conn[:quest_sources].where(quest_id: quest_id).first[:source_id])
    row1 = draft(quest_id, 0, "section one cites the staged source[^1] and stands.")
    row2 = draft(quest_id, 1, "section two cites the staged source[^1] and stands.")
    # 1.2's rounds already 2 (two off-task verdicts recorded inside 1.1's
    # completed rounds — one verdict per section per round)
    2.times { plant_offtask_round(user_id, quest_id, row2) }
    assert_equal 2, Kquest::Queries::SectionDrafts.new(conn: conn).review_rounds(quest_id, "1.2")

    # the off-task verdict is the THIRD round; 1.1 is accepted
    review_id = mint_phase(user_id, quest_id, "verification")
    scope_state(review_id, address: "1.1", row: row1, mechanical: [])
    plant_offtask!(quest_id, review_id, row2, "1.2", %w[prose])
    record_accept!(review_id, "1.1", row1)
    verdict, matched, newest = run_boundary!(quest_id, review_id)

    assert_equal :paused, verdict, "the off-task section AT the cap escalates"
    assert_equal "section-review-return", matched[:phase_kind_exit],
                 "the frozen row matched (table data); the DECISION is the pause"
    assert_equal "paused", conn[:quests].where(id: quest_id).get(:state)
    assert_equal 3, Kquest::Queries::SectionDrafts.new(conn: conn).review_rounds(quest_id, "1.2")
    note = newest_note(quest_id)
    assert note.start_with?("PROCESS_STOP: section-escalate at phase 3 (verification) — " \
                            "SECTION_ESCALATE: section 1.2"),
           "the ledgered pause names THAT section: #{note&.slice(0, 100).inspect}"
    assert_includes note, "reached 3 consecutive defect rounds (cap 3)"
    assert note.end_with?(" — route: section-escalate"),
           "the honest exit label recorded: #{note&.slice(-40, 40).inspect}"
    # the pending scoped revise minted for THAT section, waiting for the door
    pending = conn[:phases].where(quest_id: quest_id, kind: "synthesis", state: "pending")
                           .order(Sequel.desc(:id)).first
    refute_nil pending, "the escalate arm minted the pending revise for the off-task section"
    assert_equal "1.2", state_of(pending[:id])["section"]

    # the landed console_resume door → the pending revise runs → ONE more
    # round (the recheck re-arms 1.2's OWN review)
    resume!(quest_id)
    complete_phase!(pending[:id])
    conn[:section_drafts].where(id: row2[:id]).update(
      revision: 2, deliverable: "section two now cites the staged source[^1] and stands.",
      updated_at: Time.now
    )
    verdict, matched, recheck = run_boundary!(quest_id, pending[:id])
    assert_equal :entered, verdict
    assert_equal "section-review-recheck", matched[:phase_kind_exit]
    assert_equal "verification", recheck[:kind]
    assert_equal "1.2", state_of(recheck[:id])["section"], "1.2's OWN review round"
    assert_equal 0, conn[:section_defects].where(section_draft_id: row2[:id], resolved_at: nil).count
  end

  # ── I64 F1 REPAIR — the ENUMERATION (D-T's proof, PATH B lesson (29a)) ─
  #
  # Every section state × every boundary: the next minted phase is INSIDE
  # the loop whenever a section is owed, and is the quest-level round only
  # with NO owed section; "inside a scoped loop at most ONE section carries
  # an open current-revision list" is checked in each shape it can be
  # checked (the B=defects × off-task cells hold TWO lists — the state D7
  # admits; the route still serves both, the revise first, then the return's
  # fallback).
  RETURN_STATES = %i[no_draft drafted_no_list offtask_below_cap offtask_at_cap
                     offtask_above_cap_after_resume escalated_and_resumed accepted
                     superseded_by_newer_revision].freeze
  RETURN_BOUNDARIES = %i[accept defects unscoped_synthesis].freeze

  def test_the_return_fallback_is_total_over_every_section_state_and_boundary
    checked_one_list = 0
    RETURN_STATES.each do |sect|
      RETURN_BOUNDARIES.each do |bound|
        user_id, quest_id = mint_loop_quest
        source_id = stage_source(quest_id)
        anchor_warrant!(quest_id, source_id)
        row1 = draft(quest_id, 0, "section one cites the staged source[^1] and stands.")
        offtask = %i[offtask_below_cap offtask_at_cap offtask_above_cap_after_resume
                     escalated_and_resumed superseded_by_newer_revision].include?(sect)
        row2 = nil
        unless sect == :no_draft
          row2 = draft(quest_id, 1, "section two cites the staged source[^1] and stands.")
          conn[:section_drafts].where(id: row2[:id]).update(accepted_at: Sequel.lit("now()")) if sect == :accepted
        end
        # 1.2's rounds and list, per state
        n_planted = {offtask_below_cap: 0, offtask_at_cap: 2,
                     offtask_above_cap_after_resume: 3,
                     escalated_and_resumed: 2}[sect]
        n_planted.times { plant_offtask_round(user_id, quest_id, row2) } if n_planted
        if offtask && sect != :superseded_by_newer_revision
          conn[:section_defects].insert(
            user_id: user_id, quest_id: quest_id, section_draft_id: row2[:id],
            draft_revision: row2[:revision], kind: "prose", text: "the off-task prose",
            raised_by_phase_id: mint_phase(user_id, quest_id, "verification"),
            raised_by: "model"
          )
        end
        if sect == :superseded_by_newer_revision
          conn[:section_drafts].where(id: row2[:id]).update(
            revision: 2, deliverable: "section two cites the staged source[^1] and stands.",
            updated_at: Time.now
          )
          conn[:section_defects].insert(
            user_id: user_id, quest_id: quest_id, section_draft_id: row2[:id],
            draft_revision: 1, kind: "prose", text: "the stale off-task prose",
            raised_by_phase_id: mint_phase(user_id, quest_id, "verification"),
            raised_by: "model"
          )
        end
        if sect == :escalated_and_resumed
          pending = mint_phase(user_id, quest_id, "synthesis", state: "pending")
          conn[:phases].where(id: pending).update(
            result: Sequel.lit("?::jsonb", JSON.generate("section_review" => {
              section: "1.2", draft_row_id: row2[:id], draft_revision: row2[:revision]}))
          )
        end

        # the boundary
        if bound == :unscoped_synthesis
          conn[:section_drafts].where(id: row1[:id]).update(accepted_at: Sequel.lit("now()"))
          plant_bound_version!(user_id, quest_id, source_id)
          boundary_id = mint_phase(user_id, quest_id, "synthesis")
        else
          boundary_id = mint_phase(user_id, quest_id, "verification")
          scope_state(boundary_id, address: "1.1", row: row1, mechanical: [])
          plant_offtask!(quest_id, boundary_id, row2, "1.2", %w[prose]) if offtask && row2
          if bound == :accept
            record_accept!(boundary_id, "1.1", row1)
          else
            record_defects!(boundary_id, "1.1", row1, %w[prose])
          end
        end
        verdict, matched, newest = run_boundary!(quest_id, boundary_id)
        state = state_of(newest[:id])
        exit_label = matched[:phase_kind_exit]

        expected = expectation_for(sect, bound)
        assert_equal expected[:verdict], verdict,
                     "#{sect} × #{bound}: the boundary verdict"
        assert_equal expected[:exit], exit_label,
                     "#{sect} × #{bound}: the frozen matched row"
        assert_equal expected[:kind], newest[:kind],
                     "#{sect} × #{bound}: the next minted phase"
        got_scope = state&.dig("section")
        if expected[:scope].nil?
          assert_nil got_scope, "#{sect} × #{bound}: the mint's scope"
          # I65 §G6 re-aim: the changed cells mint the chapter round — the
          # level carrier rides where the quest-level round stood.
          if expected[:level]
            assert_equal expected[:level], state&.dig("level"),
                         "#{sect} × #{bound}: the level carrier (the chapter round)"
            assert_equal expected[:chapter], state&.dig("chapter"),
                         "#{sect} × #{bound}: the carrier's chapter"
            assert state["assembled"].is_a?(Array) && !state["assembled"].empty?,
                   "#{sect} × #{bound}: the carrier's assembled set"
          end
        else
          assert_equal expected[:scope], got_scope,
                       "#{sect} × #{bound}: the mint's scope"
        end
        if expected[:paused]
          assert_equal "paused", conn[:quests].where(id: quest_id).get(:state),
                       "#{sect} × #{bound}: the escalate arm pauses"
          assert_equal "pending", newest[:state]
          assert_includes newest_note(quest_id), "SECTION_ESCALATE: section 1.2"
        else
          assert_equal "active", conn[:quests].where(id: quest_id).get(:state),
                       "#{sect} × #{bound}: no pause"
        end

        # the one-list invariant, in each shape it can be checked: the
        # B=defects × off-task cells hold TWO lists (1.1's own verdict's rows
        # and the off-task list) — the state D7 admits, recorded here, never
        # asserted away
        lists = open_current_revision_lists(quest_id)
        if bound == :defects && offtask
          assert_operator lists.size, :>=, 1,
                         "#{sect} × #{bound}: the D7-admitted two-list shape (recorded, not asserted away)"
        else
          assert_operator lists.size, :<=, 1,
                          "#{sect} × #{bound}: inside a scoped loop at most ONE section carries " \
                          "an open current-revision list (read #{lists.inspect})"
          checked_one_list += 1
        end
        $stdout.puts "ENUM #{sect} × #{bound} → #{verdict} via #{exit_label} mint=#{newest[:kind]} " \
                     "scope=#{got_scope.inspect} quest=#{conn[:quests].where(id: quest_id).get(:state)}"
        $stdout.flush
      end
    end
    assert_operator checked_one_list, :>=, 19,
                   "the invariant was checkable in every shape but the five D7-admitted " \
                   "two-list ones (24 cells − 5 off-task × defects)"
    # I65 ladder-assembly §G6: the changed-cell count is PRINTED, never
    # patched silently — four cells now mint a chapter round (R7/D6).
    puts "CHANGED_CELLS=#{CHANGED_CELLS.size} of 24: " \
         "#{CHANGED_CELLS.map { |a, b| "#{a}×#{b}" }.join(', ')} — each mints the owed " \
         "chapter's round at the old step (4) (a level with accepted material is owed " \
         "until an accept newer than its stamp stands)"
    $stdout.flush
  end

  # The expectation table (states × boundaries → the minted phase). B=accept:
  # 1.1's round accepted 1.1; B=defects: 1.1's own verdict drives (the landed
  # section-revise); B=unscoped_synthesis: 1.1 already accepted, the unscoped
  # synthesis completes (D-T case 3's shape).
  #
  # I65 ladder-assembly re-aims (Grounds §G6, R7/D6 — a level with accepted
  # material is owed until an accept newer than its stamp stands): FOUR of
  # the 24 cells change — each whose quest holds an ACCEPTED section at the
  # old step (4) (nothing owed to any section) now mints a CHAPTER round:
  #   (:accept, :no_draft)      exit section-review-return (unchanged) — the
  #                             mint becomes the chapter-1 round (level carrier,
  #                             scope nil — the mint rewritten in place, §S3);
  #   (:accept, :accepted)      same law — chapter 1 (both sections accepted);
  #   (:unscoped_synthesis, :no_draft) exit citation-coverage-exit →
  #                             chapter-assemble (row 79, first match, §S3);
  #   (:unscoped_synthesis, :accepted) same law.
  # Every other cell's law is untouched (a section owed a revise/review is
  # served BEFORE any level round — the terminus order).
  CHANGED_CELLS = [[:accept, :no_draft], [:accept, :accepted],
                   [:unscoped_synthesis, :no_draft], [:unscoped_synthesis, :accepted]].freeze

  def expectation_for(sect, bound)
    case bound
    when :accept
      case sect
      when :no_draft, :accepted
        {verdict: :entered, exit: "section-review-return", kind: "verification",
         scope: nil, level: "chapter", chapter: "1", paused: false} # I65: the chapter round (R7/D6)
      when :drafted_no_list, :superseded_by_newer_revision
        {verdict: :entered, exit: "section-review-return", kind: "verification",
         scope: "1.2", paused: false}
      when :offtask_below_cap
        {verdict: :entered, exit: "section-review-return", kind: "synthesis",
         scope: "1.2", paused: false}
      else # at the cap, above the cap, escalated-and-resumed
        {verdict: :paused, exit: "section-review-return", kind: "synthesis",
         scope: "1.2", paused: true}
      end
    when :defects
      {verdict: :entered, exit: "section-revise", kind: "synthesis",
       scope: "1.1", paused: false}
    else # unscoped_synthesis
      if %i[offtask_below_cap offtask_at_cap offtask_above_cap_after_resume
            escalated_and_resumed].include?(sect)
        {verdict: :entered, exit: "section-revise-reenter", kind: "synthesis",
         scope: "1.2", paused: false}
      elsif sect == :no_draft || sect == :accepted
        {verdict: :entered, exit: "chapter-assemble", kind: "verification",
         scope: nil, level: "chapter", chapter: "1", paused: false} # I65: the chapter round (R7/D6, §S3 row 79)
      else
        {verdict: :entered, exit: "section-review-enter", kind: "verification",
         scope: "1.2", paused: false}
      end
    end
  end

  # The sections carrying an open CURRENT-revision list (the invariant's
  # read — the ONE reader's cells are the partition, the rows are the list).
  def open_current_revision_lists(quest_id)
    owed = Kquest::Queries::SectionDrafts.new(conn: conn).call(quest_id: quest_id,
                                                               user_id: conn[:quests].where(id: quest_id).get(:user_id))
    owed[:sections].filter_map do |cell|
      next unless cell[:row_id] && cell[:state] != "accepted" && cell[:deliverable]

      open = conn[:section_defects].where(section_draft_id: cell[:row_id], resolved_at: nil)
      open.any? { |d| d[:draft_revision] == cell[:revision] } ? cell[:address] : nil
    end
  end
end
