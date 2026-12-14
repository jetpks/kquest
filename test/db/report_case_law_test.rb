# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/pipeline_fixtures"
require_relative "../support/identity_fixtures"

# CASE-INSENSITIVITY IS A REFUSAL AT MINT TIME AND A RESOLUTION AT LOOKUP
# (I52 `report-identity`; §AC2, §2.9's second measured ruling).
#
# The class §2.9 measured: APFS and Shrine's `FileSystem` are case-insensitive,
# so `report-2NEpo7sxTq` and `report-2nepo7sxTQ` are two DISTINCT values to
# Postgres and ONE PATH to the store — a silent overwrite, the worst failure
# class a filename can have. Two facts make it unrepresentable and keep the
# repair honest:
#
#   * the functional unique index `UNIQUE (lower(id))` refuses the case twin at
#     insert/mint time (the retry loop already handles a collision);
#   * every handle that arrives FROM OUTSIDE goes through `lower()`, so a pasted
#     lowercase handle resolves — and the handle's CASE stays the MINT's, which
#     is why the exact `where(id:)` lookup on the same paste must MISS. Asserting
#     both halves is what stops a lane from "fixing" the case law by storing
#     lowercase handles.
#
# §G4 D6's rule, stated so the AC can be judged without argument: outside →
# `lower()`; a row already in hand → exact.
class ReportCaseLawTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "synthesis")
    @session_id = PipelineFixtures.mint_session(conn, user_id: @user_id, quest_id: @quest_id,
                                                phase_id: @phase_id)
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  # ── 1. the overwrite class is unrepresentable ────────────────────────────

  def test_two_case_twin_handles_are_refused_on_report_versions
    version(id: "report-2NEpo7sxTq")
    error = assert_raises(Sequel::UniqueConstraintViolation) do
      conn.transaction { version(id: "report-2nepo7sxTQ") }
    end
    assert_match(/uq_report_versions_id_lower/, error.message)
    assert_equal 1, conn[:report_versions].where(lower_id_is("report-2nepo7sxtq")).count,
                 "two case twins are ONE path to the store, so the second can never exist"
  end

  def test_two_case_twin_handles_are_refused_on_quests
    conn[:quests].where(id: @quest_id).update(handle: "quest-2NEpo7sxTq")
    error = assert_raises(Sequel::UniqueConstraintViolation) do
      conn.transaction do
        conn[:quests].insert(user_id: @user_id, topic: "case twin quest",
                             handle: "quest-2nepo7sxTQ",
                             web_call_budget: 0, token_budget: 0, spend_budget_usd: 0)
      end
    end
    assert_match(/uq_quests_handle_lower/, error.message)
    assert_equal 1, conn[:quests].where(lower_handle_is("quest-2nepo7sxtq")).count
  end

  # ── 2. a pasted, lowercased handle resolves — and the exact lookup misses ─

  def test_a_lowercase_paste_resolves_through_lower_and_the_exact_lookup_does_not
    id = version(id: "report-2NEpo7sxTq")

    assert_equal id, Kquest::Identity.report_version_for(conn, "report-2nepo7sxtq")[:id]
    assert_equal id, Kquest::Identity.report_version_for(conn, "kq::report-2nepo7sxtq")[:id]
    assert_equal id, Kquest::Identity.report_version_for(conn, "kq:quest-2NEpo7sxTq:report-2nepo7sxtq")[:id]

    assert_nil conn[:report_versions].where(id: "report-2nepo7sxtq").first,
               "the handle's CASE is the mint's — a lane that lowercased the stored value fails here"
    assert_equal id, conn[:report_versions].where(id: id).get(:id),
                 "and the exact lookup on the stored value finds it (§G4 D6: a row in hand is exact)"
  end

  # ── 3. the collision is a retry, not an abort ────────────────────────────

  def test_one_collision_is_retried_and_the_free_name_wins
    occupied = version(id: "report-2NEpo7sxTq")
    minted = [occupied, IdentityFixtures.handle(:report)]
    inserts = 0

    handle = Kquest::Identity.stub(:mint, ->(_type) { minted.shift }) do
      Kquest::Identity.with_minted_handle(conn, relation: :report_versions, type: :report) do |candidate|
        inserts += 1
        version(id: candidate)
        candidate
      end
    end

    assert_equal 2, inserts, "the first insert collided on the name (report_versions_pkey) and " \
                            "the second took the free name"
    refute_equal occupied, handle
    assert_equal 2, conn[:report_versions].where(quest_id: @quest_id).count
  end

  def test_a_source_that_always_collides_raises_after_the_attempt_budget
    occupied = version(id: "report-2NEpo7sxTq")
    calls = 0

    error = assert_raises(Sequel::UniqueConstraintViolation) do
      Kquest::Identity.stub(:mint, ->(_type) { calls += 1; occupied }) do
        Kquest::Identity.with_minted_handle(conn, relation: :report_versions, type: :report) do |candidate|
          version(id: candidate)
          candidate
        end
      end
    end

    # An EXACT duplicate of a report version id names the PRIMARY KEY, not the
    # functional index (measured; see Identity::NAME_INDEXES).
    assert_match(/report_versions_pkey/, error.message)
    assert_equal Kquest::Identity::ATTEMPTS, calls, "bounded at ATTEMPTS — never an infinite loop"
    assert_equal 1, conn[:report_versions].where(quest_id: @quest_id).count
  end

  def test_another_unique_violation_re_raises_immediately
    version(id: IdentityFixtures.handle(:report), version_seq: 1)
    free = IdentityFixtures.handle(:report)
    calls = 0

    error = assert_raises(Sequel::UniqueConstraintViolation) do
      Kquest::Identity.stub(:mint, ->(_type) { calls += 1; free }) do
        Kquest::Identity.with_minted_handle(conn, relation: :report_versions, type: :report) do |candidate|
          version(id: candidate, version_seq: 1) # uq_report_versions_quest_seq, not the case law
          candidate
        end
      end
    end

    assert_match(/uq_report_versions_quest_seq/, error.message)
    assert_equal 1, calls, "the loop is for a NAME collision — a sequence collision is not retried"
  end

  # ── 4. the resolver makes no visibility decision ────────────────────────

  def test_the_resolver_returns_another_users_version_and_the_door_still_refuses_it
    id = version(id: "report-2NEpo7sxTq")
    stranger = conn[:users].insert(handle: "gh-#{SecureRandom.hex(6)}",
                                   github_uid: SecureRandom.uuid,
                                   username: "u#{SecureRandom.hex(6)}",
                                   name: "Case Law Stranger", created_at: Time.now)

    row = Kquest::Identity.report_version_for(conn, "report-2nepo7sxtq")
    assert_equal id, row[:id]
    assert_equal @quest_id, row[:quest_id], "the resolver hands back the parent it found — the caller decides"

    refute Kquest::Ui::Visibility.visible_quest?(conn, user_id: stranger, quest_id: @quest_id),
           "the handle is a NAME, never a capability (§2.9's trust boundary)"
    assert Kquest::Ui::Visibility.visible_quest?(conn, user_id: @user_id, quest_id: @quest_id)
  ensure
    conn[:users].where(id: stranger).delete if stranger
  end

  private

  def lower_id_is(text) = Sequel.lit("lower(id) = ?", text)

  def lower_handle_is(text) = Sequel.lit("lower(handle) = ?", text)

  # A distinct `version_seq` per mint unless the test names one: the landed
  # `uq_report_versions_quest_seq` would otherwise fire before the case law
  # does, and the test would be measuring the wrong unique index.
  def version(id:, version_seq: nil)
    version_seq ||= (@seq = @seq.to_i + 1)
    conn[:report_versions].insert(
      id: id, user_id: @user_id, quest_id: @quest_id, version_seq: version_seq,
      synthesis_phase_id: @phase_id, created_session_id: @session_id, model: "test-model",
      body_blob_key: IdentityFixtures.body_key(conn, quest_id: @quest_id,
                                                     report_handle: id, version_seq: version_seq),
      body_sha256: "c" * 64, quest_fingerprint: "a" * 64
    )
    id
  end
end

Minitest.after_run { puts "CASE_LAW_OK" }
