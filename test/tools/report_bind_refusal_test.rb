# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/identity_fixtures"
require "digest"
require "stringio"

# I23 `citation-index` (I02 DR-19) — the finisher's refusals are HONEST on a
# fresh quest, exercised through the real report_draft / report_bind tools:
#   · an EMPTY corpus refuses ordinal-unbound with the cause and the next
#     step — never the mislabeled import-unmarked the two fresh quests'
#     syntheses died on (the heuristic's premise is a NON-EMPTY index);
#   · both refusals carry the PLACE the offending token first appears (the
#     %{section} slot, I05 DR-15) — the model's own words: "I can't list
#     report sections with available tools";
#   · a re-written section key says the draft APPENDS (the crypto spiral's
#     mechanism — report_draft never replaces);
#   · a graph alias in citation position ([^E37]) is refused, never skipped
#     beside numeric tokens that would bind standing.
class ReportBindRefusalTest < Minitest::Test
  include ToolRig

  EMPTY_CORPUS = "holds 0 sources (none staged in this quest yet — stage or fetch a source before citing)"

  def setup
    mint
    conn[:phases].where(id: @session[:phase_id]).update(kind: "synthesis")
    @draft = build_tool("report_draft")
    # The outline the addresses resolve against (chapter 1; two filed
    # questions → sections 1.1 and 1.2) — I61 §G5: the helpers draft by
    # ADDRESS, and the %{section} slot names address + title.
    chapter = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id,
                                     position: 1, title: "the scope")
    ["the filed question", "the second filed question"].each do |need|
      conn[:frontier_entries].insert(
        user_id: @user_id, quest_id: @quest_id, need: need,
        uncertainty: 3, relevance: 3, state: "open",
        spawned_by_phase_id: @session.fetch(:phase_id), chapter_id: chapter,
        chapter_set_by: "model"
      )
    end
  end

  # I61 (R3b): the drafts address a REAL section; the old free-form keys are
  # the UNPLACED coercion now. The default is the FIRST section.
  def draft(section, body)
    section, body = "1.1", section if body.nil?
    execute_tool(@draft, section: section, deliverable: body)
  end

  def version = conn[:report_versions].where(quest_id: @quest_id).order(Sequel.desc(:version_seq)).first

  def bind
    execute_tool(build_tool("report_bind"))
  end

  # I65 §S2.5 §G6 re-aim — the bind's set is the ACCEPTED set only: the
  # case's drafted deliverables plant an ACCEPT first (a direct accepted_at
  # plant — the section_review accept arm's own write, R6), so the bind's
  # citation pass still scans exactly these deliverables and refuses with
  # the landed strength.
  def accept_all
    conn[:section_drafts].where(quest_id: @quest_id).update(accepted_at: Time.now)
  end

  # The user's tenancy stages a source in ANOTHER quest — the condition that
  # made the base's import-unmarked heuristic trivially true on an empty index.
  def plant_other_quest_source(role: "citable")
    other_quest = conn[:quests].insert(handle: IdentityFixtures.handle(:quest), user_id: @user_id, topic: "another quest of this user",
                                       web_call_budget: 1, token_budget: 1, spend_budget_usd: 1.0)
    urn = "kb:src:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10]
    sha = Digest::SHA256.hexdigest(urn)
    source_id = conn[:sources].insert(
      user_id: @user_id, url: "https://example.test/#{urn}", canonical_url: "https://example.test/#{urn}",
      urn: urn, title: "Out-of-corpus source", role: role, fetched_at: Time.now,
      snapshot_sha256: sha, raw_sha256: sha, snapshot_byte_count: 1
    )
    conn[:quest_sources].insert(quest_id: other_quest, source_id: source_id, user_id: @user_id)
    source_id
  end

  def assert_nothing_bound
    assert_equal 0, conn[:report_citations].where(quest_id: @quest_id).count, "no citation row behind a refusal"
    assert_empty conn[:report_versions].where(quest_id: @quest_id),
                 "nothing stands behind a refusal — no version was ever minted (R4)"
  end

  # ── the empty corpus: the class, the cause, the next step ──────────────

  def test_an_empty_corpus_refuses_ordinal_unbound_with_the_cause_never_import_unmarked
    draft("1.1", "the report opens with a claim[^1] before any source is staged.")
    accept_all # I65 §G6 re-aim: the accepted set is what binds
    plant_other_quest_source

    assert_refusal("report_bind", "ordinal-unbound",
                   slots: {ordinal: "[^1]", section: 'in section 1.1 "the filed question"',
                           corpus: EMPTY_CORPUS, imports: "holds 0 more"},
                   planted: ["holds 0 sources", "none staged in this quest yet",
                            "stage or fetch a source before citing",
                            "stage the source first (web_fetch save:true) and re-bind"]) do
      bind
    end
    assert_nothing_bound
  end

  def test_an_ordinary_ordinal_unbound_keeps_the_landed_corpus_bytes_and_gains_the_place
    draft("1.1", "clean so far[^1]")
    draft("1.2", "beyond the corpus[^99]")
    accept_all # I65 §G6 re-aim: the accepted set is what binds
    mint_source(snapshot: "a", added_at: Time.now - 60)

    assert_refusal("report_bind", "ordinal-unbound",
                   slots: {ordinal: "[^99]", section: 'in section 1.2 "the second filed question"',
                           corpus: "holds 1 sources (ordinals 1..1)", imports: "holds 0 more"},
                   planted: ["(ordinals 1..1)"]) { bind }
    assert_nothing_bound
  end

  # ── the import premise: non-empty index ─────────────────────────────────

  def test_import_unmarked_needs_a_non_empty_index_and_names_the_place
    draft("1.1", "out of corpus[^2]")
    accept_all # I65 §G6 re-aim: the accepted set is what binds
    mint_source(snapshot: "a", added_at: Time.now - 60)
    plant_other_quest_source

    assert_refusal("report_bind", "import-unmarked",
                   slots: {ordinal: "[^2]", section: 'in section 1.1 "the filed question"'},
                   planted: ["outside this quest's corpus", "first appears in section 1.1"]) { bind }
    assert_nothing_bound
  end

  def test_an_out_of_range_ordinal_with_no_other_quest_is_a_plain_ordinal_unbound
    draft("1.1", "beyond[^2]")
    accept_all # I65 §G6 re-aim: the accepted set is what binds
    mint_source(snapshot: "a", added_at: Time.now - 60)

    assert_refusal("report_bind", "ordinal-unbound",
                   slots: {ordinal: "[^2]", section: 'in section 1.1 "the filed question"',
                           corpus: "holds 1 sources (ordinals 1..1)", imports: "holds 0 more"}) { bind }
  end

  # ── the fresh quest binds ───────────────────────────────────────────────

  def test_a_fresh_quest_draft_binds_over_the_agenda_corpus
    staged = 27.times.map { |i| mint_source(snapshot: "agenda #{i}", role: "agenda", title: "Agenda #{i}",
                                             added_at: Time.now - 900 + i) }
    draft("1.1", "the first staged source carries this[^1] and the last carries " \
                  "this[^27] and the first again[^1].")
    accept_all # I65 §G6 re-aim: the accepted set is what binds

    answer = bind

    assert_match(/\Areport_bind: version 1 bound — citations=2 ordinals dense footnote block rendered standing=true — sections=1 bound of 3 in the outline; unplaced drafts not bound: 0\z/,
                 answer)
    rows = conn[:report_citations].where(report_version_id: version[:id]).order(:ordinal).to_a
    assert_equal [staged[0][:id], staged[26][:id]], rows.map { |r| r[:source_id] }, "[^n] is the n-th STAGED source"
    assert rows.none? { |r| r[:imported] }
    assert version[:standing]
  end

  # ── the place: a two-section draft, a re-write, an unattributable body ──

  def test_the_place_is_the_section_where_the_bad_ordinal_first_appears
    draft("1.1", "cites the staged source[^1].")
    draft("1.2", "cites something that was never staged[^99].")
    accept_all # I65 §G6 re-aim: the accepted set is what binds
    mint_source(snapshot: "a", added_at: Time.now - 60)

    produced = assert_refusal("report_bind", "ordinal-unbound",
                              slots: {ordinal: "[^99]",
                                      section: 'in section 1.2 "the second filed question"',
                                      corpus: "holds 1 sources (ordinals 1..1)", imports: "holds 0 more"}) { bind }
    refute_includes produced.message, "1.1", "the clean section is not named"
    assert_nothing_bound
  end

  # (I61 §G5: the re-written-key and the two raw-body `.located` cases are
  # DELETED with the `## <key>` grammar — a revise REPLACES its region, and
  # the %{section} slot's value is the binder's own address+title locate.)

  # ── the alias marker: refused, never skipped ────────────────────────────

  def test_a_graph_alias_in_citation_position_is_refused_before_the_pass
    draft("1.1", "numeric tokens would bind[^1], but an evidence alias is not a citation[^E37].")
    accept_all # I65 §G6 re-aim: the accepted set is what binds
    mint_source(snapshot: "a", added_at: Time.now - 60)

    produced = assert_refusal("report_bind", "ordinal-unbound",
                              slots: {ordinal: "[^E37]", section: 'in section 1.1 "the filed question"',
                                      corpus: "holds 1 sources (ordinals 1..1)", imports: "holds 0 more"}) { bind }
    assert_equal "ORDINAL-UNBOUND", produced.error_class
    assert_nothing_bound
  end

  def test_the_alias_refusal_outranks_an_unresolvable_numeric_ordinal
    draft("1.1", "beyond[^99] and an alias[^K12].")
    accept_all # I65 §G6 re-aim: the accepted set is what binds

    assert_refusal("report_bind", "ordinal-unbound",
                   slots: {ordinal: "[^K12]", section: 'in section 1.1 "the filed question"',
                           corpus: EMPTY_CORPUS, imports: "holds 0 more"}) { bind }
  end

  def test_the_hash_scan_stays_first
    draft("1.1", "a hash kb:src:AAAAAAAAA1 and an alias[^E37].")
    accept_all # I65 §G6 re-aim: the accepted set is what binds

    assert_refusal("report_bind", "hash-transcription", slots: {}, planted: []) { bind }
  end

  def test_a_literal_grammar_echo_is_not_an_alias_and_the_numeric_tokens_bind
    draft("1.1", "citations in this report are corpus ordinals of the form [^n], one per source.")
    draft("1.2", "the staged source says so[^1].")
    accept_all # I65 §G6 re-aim: the accepted set is what binds
    mint_source(snapshot: "a", added_at: Time.now - 60)

    assert_match(/\Acitations=1 ordinals dense footnote block rendered standing=true — sections=2 bound of 3 in the outline; unplaced drafts not bound: 0\z/,
                 bind.split(" — ", 2).last)
  end
end
