# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/proposal_fixtures"
require_relative "../../lib/kquest/ui/operator_write"
require_relative "../../lib/kquest/queries/report_baseline"
require_relative "../../lib/kquest/queries/outline_region"

# THE PROMISE EXISTS EXACTLY ONCE, AND FINALIZE IS ITS ONLY WRITER (I55
# `frozen-artifact`; AC2, AC3, Spec §S3/§S4/§S6).
#
# Two laws, one table. AC2: a finalized quest has exactly one `report_baselines`
# row and exactly one object, at the address `BlobUploader.location_for` writes
# and nowhere else; its `sha256` is the ARTIFACT's digest; its payload is the ONE
# reader's payload at the instant of acceptance; and a second Finalize (briefings
# are plural) rewrites neither. AC3: if the artifact cannot be stored, Finalize
# REFUSES — nothing is accepted, `finalized_at` stays NULL, and no row exists —
# because "frozen" printed over a missing artifact is the failure this entry
# exists to prevent.
class ReportBaselineTest < Minitest::Test
  ReportBaseline = Kquest::Queries::ReportBaseline
  Region = Kquest::Queries::OutlineRegion

  # The injected storage failure. A plain StandardError so the assertion proves
  # `write!`'s own rescue arm (not an Engine::Error shortcut through it).
  class StoreGone < StandardError; end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    OrchestratorFixtures.sweep_all(conn)
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  def mint_quest(chapters: [{position: 1, title: "the first scope"},
                            {position: 2, title: "the second scope"}],
                 staged: [{position: 3, title: "a staged idea"}])
    t = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = t[:user_id]
    @quest_id = t[:quest_id]
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "decompose")
    chapters.each do |chapter|
      ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id,
                                     position: chapter[:position], title: chapter[:title],
                                     state: "active")
    end
    staged.each do |chapter|
      ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id,
                                     position: chapter[:position], title: chapter[:title],
                                     state: "proposed")
    end
    @quest_id
  end

  def open_session(purpose: "briefing")
    conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id, phase_id: @phase_id,
                           mode: "interactive", driver: "operator", model: "briefing-test",
                           purpose: purpose)
  end

  def finalize!
    Kquest::Ui::OperatorWrite.finalize_briefing!(conn, quest_id: @quest_id,
                                                      user: {id: @user_id, username: "the-operator"})
  end

  def row = ReportBaseline.for_quest(conn, quest_id: @quest_id)
  def address = ReportBaseline.location(conn, id: row.fetch(:id))
  def artifact = ReportBaseline.artifact(conn, row)

  # Whole-row snapshots of everything a Finalize may touch, so "no row moved" is
  # a value comparison and not five counts.
  def snapshot
    {sessions: conn[:sessions].where(quest_id: @quest_id).order(:id).all,
     quests: conn[:quests].where(id: @quest_id).all,
     phases: conn[:phases].where(quest_id: @quest_id).order(:created_at).all,
     chapters: conn[:chapters].where(quest_id: @quest_id).order(:position).all,
     report_versions: conn[:report_versions].where(quest_id: @quest_id).all,
     report_baselines: conn[:report_baselines].where(quest_id: @quest_id).all}
  end

  # ── AC2.1 exactly once, one address, one object ────────────────────────

  def test_a_finalize_writes_exactly_one_row_and_one_object_at_the_seams_address
    mint_quest
    open_session
    finalize!

    assert_equal 1, conn[:report_baselines].where(quest_id: @quest_id).count,
                 "one quest, one promise"

    parent = conn[:quests].where(id: @quest_id).get(:handle)
    expected = Kquest::BlobUploader.location_for(:baseline, quest_handle: parent,
                                                            baseline_handle: row.fetch(:id))
    assert_equal expected, address, "the address is the ONE seam's"
    assert_match(/\Areports\/#{Regexp.escape(parent)}\/v000-baseline-[1-9A-HJ-NP-Za-km-z]{10}\.md\z/, expected)
    assert_equal expected, row.fetch(:blob_key),
                 "the row's CHECK-law key IS the resolver's address (never a second spelling)"
    stored = Kquest::BlobUploader.uploaded_file(
      JSON.generate({"id" => expected, "storage" => "store"})
    ).read
    assert_equal artifact, stored, "exactly one object, at that address, byte for byte"
    # …and NO object at any other name: the writer minted one handle and stored once.
    other = Kquest::BlobUploader.location_for(:baseline, quest_handle: parent,
                                                        baseline_handle: Kquest::Identity.mint(:baseline))
    assert_raises(Shrine::FileNotFound, "a second address is empty — one mint, one store") do
      Kquest::BlobUploader.uploaded_file(JSON.generate({"id" => other, "storage" => "store"})).read
    end
  end

  def test_the_sha_is_the_artifact_bytes_digest_not_a_re_rendered_region
    mint_quest
    open_session
    finalize!

    assert_equal "character(64)", conn.fetch(<<~SQL).first[:t]
      SELECT format_type(a.atttypid, a.atttypmod) AS t FROM pg_attribute a
       WHERE a.attrelid = 'report_baselines'::regclass AND a.attname = 'sha256'
    SQL
    pinned = row.fetch(:sha256).strip
    assert_equal Digest::SHA256.hexdigest(artifact), pinned,
                 "SHA-256 over the stored bytes, byte for byte"
    # The tree moves; the pinned digest does NOT follow it — the promise is frozen
    # at Finalize and is never a re-render taken later.
    conn[:chapters].where(quest_id: @quest_id, position: 1).update(title: "renamed after Finalize")
    refute_equal Digest::SHA256.hexdigest("#{Region.render(payload_now)}\n"), pinned,
                 "and NOT a re-render taken later — the promise is frozen at Finalize"
    assert_equal pinned, row.fetch(:sha256).strip
  end

  def test_a_second_raw_insert_for_the_same_quest_is_refused_by_the_database
    mint_quest
    open_session
    finalize!
    existing = row
    fresh = Kquest::Identity.mint(:baseline)

    error = assert_raises(Sequel::UniqueConstraintViolation) do
      conn.transaction(savepoint: true) do
        conn[:report_baselines].insert(
          id: fresh, user_id: @user_id, quest_id: @quest_id,
          blob_key: Kquest::BlobUploader.location_for(
            :baseline, quest_handle: conn[:quests].where(id: @quest_id).get(:handle),
                       baseline_handle: fresh
          ),
          sha256: Digest::SHA256.hexdigest("another"), created_session_id: existing[:created_session_id]
        )
      end
    end
    assert_includes error.message, "uq_report_baselines_quest",
                    "`UNIQUE (quest_id)` IS the exactly-once law, and it names itself"
    assert_equal 1, conn[:report_baselines].where(quest_id: @quest_id).count
  end

  # ── AC2.2 the payload is the reader's, at the instant of acceptance ────

  def test_the_artifact_parses_to_the_payload_the_one_reader_returned_at_the_same_instant
    mint_quest
    open_session
    before = payload_now
    finalize!
    parsed = Region.parse(artifact)

    assert_equal before[:cap], parsed[:cap]
    assert_equal before[:more], parsed[:more]
    assert_equal before[:totals], parsed[:totals]
    assert_equal before[:map], parsed[:map]
    assert_equal before[:sections], parsed[:sections],
                 "sections, totals and map are the reader's values — no section, address, θ or " \
                 "count is re-derived by the writer"
  end

  def test_a_first_finalize_carries_a_fresh_skeleton_and_no_prose_and_no_staged_row
    mint_quest
    open_session
    finalize!
    parsed = Region.parse(artifact)

    assert(parsed[:sections].all? { |s| s[:section] == "fresh" },
           "nothing has been written yet: every section is fresh")
    assert(parsed[:sections].all? { |s| s[:chain].all? { |step| step[:state] == "open" } },
           "and every chain step is open")
    assert_equal 0, parsed[:totals][:with_content]
    assert_equal 2, parsed[:totals][:sections]

    text = artifact
    refute_includes text, "a staged idea", "a staged row is not scope and never reaches the promise"
    refute_includes text, "\"staged\"", "the payload carries no staged key at all"
    refute_includes text, "proposed"
    # the region's only non-JSON bytes are its two marker lines, and it carries no prose
    lines = text.lines(chomp: true)
    assert_equal Region::BEGIN_MARKER, lines.first
    assert_equal Region::END_MARKER, lines[-1],
                 "the baseline artifact is `region + \"\\n\"` — the promise and nothing else"
    assert_equal 1, text.lines.count { |l| l.include?(Region::BEGIN_MARKER) }
    assert_equal 1, text.lines.count { |l| l.include?(Region::END_MARKER) }
    assert_equal [], lines.select { |l| l.start_with?("## ") }
    assert_equal "#{Region.render(payload_now)}\n", text,
                 "the baseline artifact IS the rendered region plus one newline — nothing else"
  end

  # ── AC2.3 first wins ───────────────────────────────────────────────────

  def test_a_second_finalize_leaves_the_row_and_the_file_byte_identical
    mint_quest
    open_session
    finalize!
    first_row = row
    first_bytes = artifact

    open_session
    second = finalize!

    refute_nil second.fetch(:finalized_at), "the second briefing's Finalize still accepts ITS skeleton"
    assert_equal first_row, row, "same row, column for column — no second handle was minted"
    assert_equal first_bytes, artifact, "same bytes at the same address"
    assert_equal 1, conn[:report_baselines].where(quest_id: @quest_id).count
  end

  # ── AC2.4 one writer ───────────────────────────────────────────────────

  def test_the_baseline_row_is_inserted_in_exactly_one_place_in_the_tree
    root = File.expand_path("../..", __dir__)
    hits = Dir.chdir(root) { `grep -rn "report_baselines\\]\\.insert" lib slices app 2>/dev/null` }
           .lines.map(&:strip).reject(&:empty?)

    assert_equal 1, hits.size, "one writer: #{hits.inspect}"
    assert_includes hits.first, "lib/kquest/queries/report_baseline.rb"
  end

  # ── AC3. Finalize refuses rather than lie ──────────────────────────────

  def test_a_store_failure_refuses_the_finalize_and_accepts_nothing
    mint_quest
    session_id = open_session
    before = snapshot

    error = assert_raises(Kquest::Engine::Error) do
      failing_store { finalize! }
    end
    assert_includes error.message, "the baseline artifact could not be written"
    assert_includes error.message, "StoreGone", "the storage error is named"
    assert_includes error.message, "Finalize is refused"
    assert_includes error.message, "nothing was accepted and the skeleton is still in briefing"

    assert_nil conn[:sessions].where(id: session_id).get(:finalized_at), "no acceptance was recorded"
    assert_nil conn[:sessions].where(id: session_id).get(:ended_at), "and the session was not ended"
    assert_equal 0, conn[:report_baselines].where(quest_id: @quest_id).count, "no row exists"
    assert_equal before, snapshot, "every row is identical — a refused Finalize writes nothing"
  end

  def test_the_retry_after_a_refused_finalize_succeeds_with_one_row_and_one_object
    mint_quest
    open_session
    assert_raises(Kquest::Engine::Error) { failing_store { finalize! } }

    row_ = finalize!

    refute_nil row_.fetch(:finalized_at)
    assert_equal 1, conn[:report_baselines].where(quest_id: @quest_id).count
    assert_equal Digest::SHA256.hexdigest(artifact), row.fetch(:sha256).strip
    assert_equal Region::BEGIN_MARKER, artifact.lines.first.chomp
  end

  def test_the_ordering_is_in_the_code_the_gate_names
    root = File.expand_path("../..", __dir__)
    writer = File.read(File.join(root, "lib", "kquest", "queries", "report_baseline.rb"))
    command = File.read(File.join(root, "lib", "kquest", "ui", "operator_write.rb"))
    finalize = command[/def finalize_briefing!.*?\n      end\n/m]

    refute_nil finalize
    write_at = finalize.index("ReportBaseline.write!")
    bank_at = finalize.index("bank_session!")
    stamp_at = finalize.index("update(finalized_at:")
    refute_nil write_at
    refute_nil bank_at
    refute_nil stamp_at
    assert_operator write_at, :<, bank_at,
                    "the promise is written BEFORE the session is banked"
    assert_operator bank_at, :<, stamp_at,
                    "and `finalized_at` is stamped last — a stamp cannot precede its promise"
    assert_operator writer.index("BlobUploader.store"), :<, writer.index("report_baselines].insert"),
                    "inside write!, the blob is written before the row"
  end

  # ── AC5's first three rungs, on the reader ─────────────────────────────

  def test_absence_is_named_not_fabricated
    mint_quest
    not_finalized = ReportBaseline.absence(conn, quest_id: @quest_id)
    assert_equal "not_finalized", not_finalized.fetch(:reason)
    assert_equal ReportBaseline::NOT_FINALIZED, not_finalized.fetch(:sentence)
    refute not_finalized.fetch(:present)
    assert_equal 0, conn[:report_baselines].where(quest_id: @quest_id).count,
                 "reading an absence writes nothing"

    open_session
    finalize!
    assert_nil ReportBaseline.absence(conn, quest_id: @quest_id), "present: no absence to name"

    # a row whose object is gone — the missing_object rung, at its own address
    Kquest::BlobUploader.storages[:store].delete(address)
    missing = ReportBaseline.absence(conn, quest_id: @quest_id)
    assert_equal "missing_object", missing.fetch(:reason)
    assert_equal format(ReportBaseline::MISSING_OBJECT, address), missing.fetch(:sentence)
    assert_includes missing.fetch(:sentence), address
    assert_equal 1, conn[:report_baselines].where(quest_id: @quest_id).count,
                 "and it writes nothing either"
  end

  def test_the_pre_artifact_rung_is_a_finalize_from_before_this_iteration
    mint_quest
    open_session
    # the pre-entry shape: a finalized briefing session and NO baseline row
    session_id = conn[:sessions].where(quest_id: @quest_id, ended_at: nil).get(:id)
    conn[:sessions].where(id: session_id).update(ended_at: Sequel.lit("now()"))
    conn[:sessions].where(id: session_id).update(finalized_at: Sequel.lit("now()"))

    absence = ReportBaseline.absence(conn, quest_id: @quest_id)
    assert_equal "pre_artifact", absence.fetch(:reason)
    assert_equal "no baseline — this quest was finalized before the artifact existed",
                 absence.fetch(:sentence)
    assert_equal 0, conn[:report_baselines].where(quest_id: @quest_id).count,
                 "a pre-entry quest reads a named absence; nothing is reconstructed"
  end

  private

  def payload_now
    Kquest::Queries::ContractedOutline.new(conn: conn).call(quest_id: @quest_id)
  end

  # The store fails for the baseline kind ONCE and delegates everything else.
  def failing_store
    original = Kquest::BlobUploader.method(:store)
    raiser = lambda do |io, **ids|
      raise StoreGone, "the storage backend is gone" if ids[:kind] == :baseline

      original.call(io, **ids)
    end
    Kquest::BlobUploader.stub(:store, raiser) do
      yield
    end
  end
end

Minitest.after_run { puts "BASELINE_FINALIZE_OK" }
