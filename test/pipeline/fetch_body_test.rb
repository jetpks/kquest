# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/pipeline_fixtures"
require_relative "../support/identity_fixtures"

# The fixture-injected fetch body: content-addressed registration, dedup,
# and the minted-complete ledger row.
class FetchBodyTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def teardown
    PipelineFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  # The I01 seed's s1 fixture bytes — the design corpus's own re-derivation
  # lands urn kb:src:G4QeEUXJeL through the pipeline's Base58 + CanonicalUrl.
  S1_CANONICAL = "https://fixture.example/definitions-note"
  S1_BODY = <<~S1.chomp
    The t-statistic is the ratio of an estimated coefficient to its standard error.
    Under the null hypothesis of a zero coefficient the t-statistic converges in distribution to the standard normal.
    A confidence interval for a coefficient is the estimate plus or minus the critical value times the standard error.
    Fixture text synthesized for the kquest I01 seed; it quotes no real source.
  S1

  def fetch_s1(quest_id:, url: S1_CANONICAL)
    Kquest::Pipeline::FetchBody.call(
      user_id: @user_id, url: url, title: "Fixture definitions note (synthetic)", role: "citable",
      snapshot_text: S1_BODY, raw_body: "raw-envelope:s1:#{S1_BODY}", quest_id: quest_id,
      phase_id: @phase_id, conn: conn
    )
  end

  def test_registration_with_design_urn_blob_read_back_membership_and_minted_complete_row
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]

    result = fetch_s1(quest_id: tenancy[:quest_id])
    assert_equal "kb:src:G4QeEUXJeL", result[:urn]
    assert_equal true, result[:created]

    source = conn[:sources].where(id: result[:source_id]).first
    assert_equal S1_CANONICAL, source[:canonical_url]
    assert_equal Digest::SHA256.hexdigest(S1_BODY), source[:snapshot_sha256].strip

    # Blob read-back through the uploader (location-addressed, Grounds
    # decision 6 — NOT the generated blob-key columns).
    location = Kquest::BlobUploader.location_for(:snapshot, user: @user_id, source_urn: result[:urn])
    read_back = Kquest::BlobUploader.uploaded_file(JSON.generate({"id" => location, "storage" => "store"}))
    assert_equal S1_BODY, read_back.read
    raw_job = conn[:embed_jobs].where(kind: "fetch", source_id: source[:id]).first
    raw_location = Kquest::BlobUploader.location_for(:raw, user: @user_id, fetch_id: raw_job[:id])
    assert_equal "raw-envelope:s1:#{S1_BODY}",
      Kquest::BlobUploader.uploaded_file(JSON.generate({"id" => raw_location, "storage" => "store"})).read

    # Membership registered for the requesting quest.
    assert conn[:quest_sources].where(quest_id: tenancy[:quest_id], source_id: result[:source_id]).first

    # The job row minted COMPLETE — with NO usage link (web-call budget is
    # the web ops' ledger, not token spend).
    job = conn[:embed_jobs].where(kind: "fetch", source_id: result[:source_id]).first
    refute_nil job
    assert_equal "complete", job[:state]
    assert_equal 1, job[:done_items]
    assert_equal "fetch:#{@user_id}:#{result[:urn]}", job[:idem_key]
    assert_nil job[:usage_event_id]
    assert_equal 0, conn[:usage_events].where(user_id: @user_id).count
  end

  def test_fetch_once_dedup_by_content_address_and_changed_page_refetches
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    other_quest = conn[:quests].insert(handle: IdentityFixtures.handle(:quest), user_id: @user_id, topic: "Second fixture quest",
      web_call_budget: 8, token_budget: 100_000, spend_budget_usd: 1.0)

    first = fetch_s1(quest_id: tenancy[:quest_id])
    again = fetch_s1(quest_id: other_quest) # same bytes, DIFFERENT quest

    # Fetch-once per user: same source row; the second quest's membership
    # registers on the dedup path (one source serves many quests).
    assert_equal false, again[:created]
    assert_equal first[:source_id], again[:source_id]
    assert conn[:quest_sources].where(quest_id: other_quest, source_id: first[:source_id]).first
    assert_equal 1, conn[:sources].where(user_id: @user_id).count
    assert_equal 2, conn[:quest_sources].where(source_id: first[:source_id]).count

    # A changed page is a NEW content address → a new source row, not an
    # overwrite (D3 content-address identity).
    changed = fetch_s1(quest_id: tenancy[:quest_id], url: S1_CANONICAL) # same url...
    assert_equal false, changed[:created] # ...same bytes → dedup, not a refetch

    refetch = Kquest::Pipeline::FetchBody.call(
      user_id: @user_id, url: S1_CANONICAL, title: "Fixture definitions note (rev 2)", role: "citable",
      snapshot_text: "#{S1_BODY}\nAdded paragraph in revision two.", raw_body: "raw-envelope:s1:rev2",
      quest_id: tenancy[:quest_id], phase_id: tenancy[:phase_id], conn: conn
    )
    assert_equal true, refetch[:created]
    refute_equal first[:source_id], refetch[:source_id]
    refute_equal first[:urn], refetch[:urn]
    assert_equal 2, conn[:sources].where(user_id: @user_id).count
  end

  def test_tracking_param_strip_collapses_identity
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]

    # The s2 demonstration: the url carries ?utm_source=newsletter; the
    # canonical form does not — both fetches collapse to ONE source.
    tracked = fetch_s1(quest_id: tenancy[:quest_id],
                       url: "#{S1_CANONICAL}?utm_source=newsletter")
    clean = fetch_s1(quest_id: tenancy[:quest_id], url: S1_CANONICAL)

    assert_equal false, clean[:created]
    assert_equal tracked[:source_id], clean[:source_id]
    assert_equal "https://fixture.example/definitions-note",
      conn[:sources].where(id: tracked[:source_id]).first[:canonical_url]
    assert_equal 1, conn[:sources].where(user_id: @user_id).count
  end

  # ── the production wiring (plan-20261129T052210Z-chunk-chain ENTRY 1 §1):
  # the fetch door mints the source's chunk job in the ingestion transaction,
  # on BOTH register paths ─────────────────────────────────────────

  def test_the_chunk_job_is_minted_on_the_new_source_path
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    @phase_id = tenancy[:phase_id]
    result = fetch_s1(quest_id: tenancy[:quest_id])
    strategy_id = PipelineFixtures.mint_strategy(conn) # the sole seeded para-800 row

    job = conn[:embed_jobs].where(kind: "chunk", source_id: result[:source_id]).first
    refute_nil job, "the fetch door minted the source's chunk job"
    assert_equal "complete", job[:state], "the Inline processor ran it in-request"
    assert_equal "chunk:#{strategy_id}:src:#{result[:source_id]}", job[:idem_key]
    assert_equal tenancy[:quest_id], job[:quest_id]
    assert_equal tenancy[:phase_id], job[:phase_id]
  end

  def test_the_dedup_path_mints_too_and_a_restage_mints_nothing_new
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    @phase_id = tenancy[:phase_id]
    first = fetch_s1(quest_id: tenancy[:quest_id])
    assert_equal 1, conn[:embed_jobs].where(kind: "chunk", source_id: first[:source_id]).count

    # The re-stage rides the content-dedup path: the mint is the idem noop
    # (J-IDEM) — nothing new, the original job serves.
    again = fetch_s1(quest_id: tenancy[:quest_id])
    assert_equal false, again[:created]
    assert_equal 1, conn[:embed_jobs].where(kind: "chunk", source_id: first[:source_id]).count
  end

  def test_quest_id_nil_mints_no_chunk_job
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    @phase_id = tenancy[:phase_id]
    result = Kquest::Pipeline::FetchBody.call(
      user_id: @user_id, url: S1_CANONICAL, title: "Membership-less fixture", role: "citable",
      snapshot_text: S1_BODY, raw_body: "raw-envelope:s1:none", quest_id: nil,
      phase_id: @phase_id, conn: conn
    )

    assert_nil conn[:embed_jobs].where(kind: "chunk", source_id: result[:source_id]).first,
               "a membership-less source is inert: quest_id nil mints nothing"
  end

  def test_zero_strategy_rows_raise_loud_naming_chunk_strategies
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    @phase_id = tenancy[:phase_id]
    rows = conn[:chunk_strategies].all
    conn[:chunk_strategies].delete
    begin
      error = assert_raises(Kquest::Pipeline::Error) { fetch_s1(quest_id: tenancy[:quest_id]) }
      assert_includes error.message, "chunk_strategies"
      assert_match(/hanami db prepare|mint a strategy row/, error.message,
                   "the operator action is named")
    ensure
      # Ordering-hardened restore (the seed-contract delete+insert shape):
      # the ORIGINAL rows, original uuids, before any teardown runs.
      rows.each { |row| conn[:chunk_strategies].insert(row) }
    end
    # The raise rolled back the whole ingestion: no source row, no fetch row.
    assert_empty conn[:sources].where(user_id: @user_id)
  end

  def test_more_than_one_strategy_row_raises_loud_never_an_arbitrary_pick
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    @phase_id = tenancy[:phase_id]
    extra_id = conn[:chunk_strategies].insert(name: "para-400-test", version: 1,
      target_bytes: 400, overlap_bytes: 0, paragraph_aligned: true)
    begin
      error = assert_raises(Kquest::Pipeline::Error) { fetch_s1(quest_id: tenancy[:quest_id]) }
      assert_includes error.message, "chunk_strategies"
      assert_match(/ambiguous default/, error.message)
    ensure
      conn[:chunk_strategies].where(id: extra_id).delete
    end
  end
  # ── the 2026-11-27 concurrency fixes (the briefing agent's own bug report:
  # intermittent PG::TRDeadlockDetected/unique-violation in staging) ──────

  # A connection proxy whose FIRST n transactions raise a deadlock — the
  # bounded-retry contract: transient deadlocks retry instead of teaching
  # the agent a fake failure; past the cap they raise.
  class DeadlockedOnce
    def initialize(inner, failures)
      @inner = inner
      @failures = failures
    end

    def transaction(*args, &block)
      if @failures.positive?
        @failures -= 1
        raise Sequel::SerializationFailure
      end
      @inner.transaction(*args, &block)
    end

    def [](name) = @inner[name]
  end

  def test_transient_deadlocks_retry_to_success_under_the_cap
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    @phase_id = tenancy[:phase_id]
    quest_id = conn[:quests].insert(handle: IdentityFixtures.handle(:quest), user_id: @user_id, topic: "fetch-body-deadlock-test",
                                    web_call_budget: 8, token_budget: 1000,
                                    spend_budget_usd: 1.0)
    result = Kquest::Pipeline::FetchBody.call(
      user_id: @user_id, url: S1_CANONICAL, title: "deadlock retry", role: "citable",
      snapshot_text: "deadlock-retry-body", raw_body: "raw-deadlock",
      quest_id: quest_id, conn: DeadlockedOnce.new(conn, 2)
    )
    assert result[:created], "two transient deadlocks, then the registration lands"
    assert_equal quest_id, conn[:quest_sources].where(source_id: result[:source_id])
                                            .get(:quest_id)
  end

  def test_persistent_deadlocks_raise_at_the_cap_never_loop_forever
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    @phase_id = tenancy[:phase_id]
    assert_raises(Sequel::SerializationFailure) do
      Kquest::Pipeline::FetchBody.call(
        user_id: @user_id, url: S1_CANONICAL, title: "deadlock cap", role: "citable",
        snapshot_text: "deadlock-cap-body", raw_body: "raw-cap",
        quest_id: nil, conn: DeadlockedOnce.new(conn, 99)
      )
    end
  end

  def test_the_insert_is_conflict_tolerant_when_the_race_is_lost
    # The race, deterministically: the existence check misses (no row yet),
    # but the INSERT lands on a conflict because a concurrent writer won.
    # Simulated by pre-inserting the row between the check and the insert —
    # ON CONFLICT DO NOTHING degrades to the dedup path: the winner's row
    # serves, membership registers, no UniqueViolation ever surfaces.
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    @phase_id = tenancy[:phase_id]
    quest_id = conn[:quests].insert(handle: IdentityFixtures.handle(:quest), user_id: @user_id, topic: "fetch-body-race-test",
                                    web_call_budget: 8, token_budget: 1000,
                                    spend_budget_usd: 1.0)
    canonical = Kquest::Pipeline::CanonicalUrl.call(S1_CANONICAL)
    snapshot_sha = Digest::SHA256.hexdigest("raced-body")
    urn = "kb:src:" + Kquest::Pipeline::Base58.encode(
      Digest::SHA256.digest(canonical + snapshot_sha)
    )[0, 10]
    winner_id = conn[:sources].insert(
      user_id: @user_id, url: S1_CANONICAL, canonical_url: canonical, urn: urn,
      title: "the winner", role: "citable", fetched_at: Time.now.floor(6),
      snapshot_sha256: snapshot_sha, raw_sha256: Digest::SHA256.hexdigest("raw-winner"),
      snapshot_byte_count: "raced-body".bytesize
    )
    result = Kquest::Pipeline::FetchBody.call(
      user_id: @user_id, url: S1_CANONICAL, title: "the loser", role: "citable",
      snapshot_text: "raced-body", raw_body: "raw-loser",
      quest_id: quest_id, conn: conn
    )
    refute_equal winner_id, nil
    assert_equal winner_id, result[:source_id], "the race's loser serves the winner's row"
    refute result[:created], "created is honest: our insert did not land"
    assert_equal quest_id, conn[:quest_sources].where(source_id: winner_id).get(:quest_id),
                 "membership registers against the winner's row"
  end
end
