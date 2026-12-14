# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/pipeline_fixtures"
require_relative "../support/proposal_fixtures"
require_relative "../../lib/kquest/queries/outline_region"
require_relative "../../lib/kquest/queries/report_binding"

# THE MACHINE REGION (I55 `frozen-artifact`; AC1, Spec §S1/§S2).
#
# A bound report version carries the outline it was written from, in a delimited
# JSON region at the head of its own markdown. This file proves the three things
# that make it a DOCUMENT and not a convention: it round-trips attribute for
# attribute (nils included, `[]` included), it cannot collide with the writer's
# `## <key>` grammar or forge its own markers (a JSON string can never be a line),
# and a real `report_bind` artifact still names the WRITER's section while the
# region — even one carrying `[^1]` and `kb:src:abc` — mints no citation and
# trips no refusal.
class OutlineRegionTest < Minitest::Test
  Region = Kquest::Queries::OutlineRegion

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    OrchestratorFixtures.sweep_all(conn)
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  # ── the hard fixture (§AC1) ────────────────────────────────────────────
  #
  # A chapter whose TITLE equals the end marker; a question need carrying a
  # newline, `## a-heading`, `[^1]` and `kb:src:abc`; `parent_address: nil` on
  # both chapters; `warrant: nil` on the question; `theta.reason` nil;
  # `chain[0].expansion_kind` nil; a `retired` chapter with no warrant.
  END_MARKER_TITLE = "<!-- kq:outline:v1:end -->"
  HOSTILE_NEED = "a need\nwith a newline\n## a-heading\n[^1] and kb:src:abc"

  def branch(position:, title:, state: "active")
    {position: position, title: title, state: state}
  end

  def hard_payload
    {
      cap: 200, more: 0,
      totals: {sections: 3, settled: 0, partial: 1, fresh: 2, owed: 2, with_content: 1,
               out_of_scope: 1},
      map: {open: 0},
      sections: [
        {address: "1", level: 1, parent_address: nil, kind: "chapter", title: END_MARKER_TITLE,
         chapter: branch(position: 1, title: END_MARKER_TITLE), chain: [],
         section: "partial", open: 0, closed: 0,
         theta: {value: "depth", set_by: "operator", reason: nil, set_on: "quest",
                 inherited: false},
         warrant: {claims: 0, terminal: 0, path_closed: 0, open: 0}},
        {address: "1.1", level: 2, parent_address: "1", kind: "question", title: HOSTILE_NEED,
         chapter: branch(position: 1, title: END_MARKER_TITLE),
         chain: [{question_seq: 8, state: "open", depth: 1, expansion_kind: nil}],
         section: "fresh", open: 1, closed: 0,
         theta: {value: "depth", set_by: "operator", reason: nil, set_on: "quest",
                 inherited: true},
         warrant: nil},
        {address: "2", level: 1, parent_address: nil, kind: "chapter", title: "the retired one",
         chapter: branch(position: 2, title: "the retired one", state: "retired"), chain: [],
         section: "fresh", open: 0, closed: 0,
         theta: {value: "breadth", set_by: "model", reason: "the operator's why",
                 set_on: "chapter", inherited: false},
         warrant: nil}
      ]
    }
  end

  # ── 1. the round trip ──────────────────────────────────────────────────

  def test_render_then_parse_round_trips_the_hard_fixture_attribute_for_attribute
    payload = hard_payload
    text = Region.render(payload)
    parsed = Region.parse(text)

    assert_equal payload[:cap], parsed[:cap]
    assert_equal payload[:more], parsed[:more]
    assert_equal payload[:totals], parsed[:totals]
    assert_equal payload[:map], parsed[:map]
    assert_equal payload[:sections], parsed[:sections],
                 "element for element, in document order — nothing re-ordered, re-nested or dropped"
    # the nils and the empty array are VALUES, not absences of a key
    assert_nil parsed[:sections][0][:parent_address]
    assert_nil parsed[:sections][1][:warrant]
    assert_nil parsed[:sections][1][:theta][:reason]
    assert_nil parsed[:sections][1][:chain][0][:expansion_kind]
    assert_equal [], parsed[:sections][0][:chain], "a chapter's chain is [], never nil"
    assert_equal END_MARKER_TITLE, parsed[:sections][0][:title],
                 "a title equal to the end marker survives as a value"
    assert_equal HOSTILE_NEED, parsed[:sections][1][:title],
                 "a title carrying a newline, a heading and citation tokens survives byte for byte"
    # byte identity of the whole document, the AC's own comparison
    assert_equal JSON.generate(payload), JSON.generate(parsed.slice(:cap, :more, :totals, :map,
                                                                    :sections))
  end

  def test_the_region_can_neither_forge_a_writer_heading_nor_its_own_markers
    text = Region.render(hard_payload)
    lines = text.lines(chomp: true)

    assert_equal Region::BEGIN_MARKER, lines.first, "the region begins at offset 0"
    assert_equal Region::END_MARKER, lines.last
    assert_equal [], lines.select { |l| l.start_with?("## ") },
                 "no line of the region starts with `## ` — the writer's grammar is not reachable " \
                 "from any field value"
    # the markers count exactly once each, as whole lines
    assert_equal 1, lines.count(Region::BEGIN_MARKER)
    assert_equal 1, lines.count(Region::END_MARKER)
    # and the interior is ONE JSON document: its only non-JSON bytes are the markers
    interior = lines[1..-2].join("\n")
    assert_equal "kq:outline:v1", JSON.parse(interior).fetch("format")
    assert_equal lines[1..-2], interior.lines(chomp: true),
                 "the interior is exactly the JSON, line for line"
    assert_equal [], text.to_s.scan(/^## /), "no `## ` anywhere in the document"
    # the writer's own heading reader finds nothing in it
    assert_equal [], text.scan(/^## .+/),
                 "the writer's own heading grammar (a literal `## ` line) finds nothing in it"
  end

  # ── 2. extract's three laws ────────────────────────────────────────────

  def test_extract_takes_the_first_begin_and_the_first_end_after_it
    region = Region.render(hard_payload)
    body = Region.extract(region)
    assert_equal region, "#{Region::BEGIN_MARKER}\n#{body}\n#{Region::END_MARKER}"

    document = "#{region}\n\n## the-question\nthe prose follows, untouched."
    assert_equal body, Region.extract(document),
                 "a document whose region is followed by the writer's prose returns the same region"

    # a body line that IS the end marker after the real one is ignored: the first
    # end marker after the begin wins.
    doubled = "#{region}\n#{Region::END_MARKER}\n## the-question\nthe prose."
    assert_equal body, Region.extract(doubled)

    # and a forged marker inside a title cannot shift the boundary — there is none:
    # the title is a JSON value, so `extract` finds the same first end marker.
    assert_includes body, END_MARKER_TITLE
    assert_equal body, Region.extract("#{region}\n#{END_MARKER_TITLE}")
  end

  def test_an_artifact_with_no_region_is_nil_not_an_error
    assert_nil Region.extract("## the-question\nthe model's prose only\n")
    assert_nil Region.parse("## the-question\nthe model's prose only\n")
    assert_nil Region.extract("")
  end

  def test_a_begin_without_an_end_raises
    text = "#{Region::BEGIN_MARKER}\n{\n  \"format\": \"kq:outline:v1\"\n"

    error = assert_raises(Kquest::Engine::Error) { Region.extract(text) }
    assert_includes error.message, "truncated"
    assert_includes error.message, "never an empty outline"
    assert_raises(Kquest::Engine::Error, "a corrupt artifact is never flattened into an absence") do
      Region.parse(text)
    end
  end

  def test_an_unknown_tag_raises_naming_the_tag
    newer = "<!-- kq:outline:v2:begin -->\n{\"format\": \"kq:outline:v2\"}\n" \
            "<!-- kq:outline:v2:end -->"

    error = assert_raises(Kquest::Engine::Error) { Region.parse(newer) }
    assert_includes error.message, "v2", "the tag is named"
    assert_includes error.message, "refused loudly rather than misread"
    # a DIFFERENT tag anywhere in the artifact is refused, not read as "no region"
    assert_raises(Kquest::Engine::Error) do
      Region.parse("## the-question\n#{Region::BEGIN_MARKER}\n<!---- kq:outline:v9:end -->")
    end
  end

  def test_an_unknown_key_at_any_level_raises
    rendered = JSON.parse(Region.render(hard_payload).lines[1..-2].join("\n"))

    # top level
    assert_unknown_key(rendered.merge("staged" => []), "staged")
    # a totals key
    assert_unknown_key(deep(rendered) { |d| d["totals"]["warranted"] = 1 }, "warranted")
    # a section key
    assert_unknown_key(deep(rendered) { |d| d["sections"][0]["body"] = "prose" }, "body")
    # a nested chapter key
    assert_unknown_key(deep(rendered) { |d| d["sections"][0]["chapter"]["intent"] = "x" }, "intent")
    # a chain-step key
    assert_unknown_key(deep(rendered) { |d| d["sections"][1]["chain"][0]["claim"] = "x" }, "claim")
    # a theta key
    assert_unknown_key(deep(rendered) { |d| d["sections"][0]["theta"]["mode"] = "x" }, "mode")
    # a warrant key
    assert_unknown_key(deep(rendered) { |d| d["sections"][0]["warrant"]["settled"] = 1 },
                       "settled")
  end

  def test_a_missing_key_is_never_read_as_a_default
    rendered = JSON.parse(Region.render(hard_payload).lines[1..-2].join("\n"))
    stripped = deep(rendered) { |d| d["sections"][1].delete("warrant") }

    error = assert_raises(Kquest::Engine::Error) { Region.parse(wrap(stripped)) }
    assert_includes error.message, "warrant"
    assert_includes error.message, "a half-document"

    error = assert_raises(Kquest::Engine::Error) { Region.render(hard_payload.reject { |k, _| k == :map }) }
    assert_includes error.message, "map"

    bad_type = deep(rendered) { |d| d["cap"] = "200" }
    error = assert_raises(Kquest::Engine::Error) { Region.parse(wrap(bad_type)) }
    assert_includes error.message, "not an Integer"
  end

  # ── 3. the markers live in exactly one production file ─────────────────

  def test_the_two_markers_are_spelled_in_exactly_one_production_file
    root = File.expand_path("../..", __dir__)
    hits = Dir.chdir(root) { `grep -rln "kq:outline:v1" --include=*.rb lib slices app 2>/dev/null` }
           .lines.map(&:strip).reject(&:empty?)

    assert_equal ["lib/kquest/queries/outline_region.rb"], hits,
                 "the two constants are the ONLY spelling of a marker in production source " \
                 "(a second one is the drift the region exists to prevent)"
  end

  # ── 4. a REAL bound artifact: the writer's heading, and no citation from the region ─

  def test_a_real_bound_artifact_names_the_writers_section_and_the_region_adds_no_heading
    mint_quest
    ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id, position: 1,
                                   title: "the scope the operator accepted", state: "active")
    ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                    phase_id: synthesis_phase_id, need: "the filed question",
                                    chapter_id: conn[:chapters].where(quest_id: @quest_id).first
                                                     .fetch(:id))
    source = OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                              snapshot: "the cited span")

    draft_and_bind(body: "A claim [^1] anchored in the corpus.")

    bound = bound_artifact
    # I65 §G6 re-aim: the machine-written FRAME precedes the region (composed
    # before the scans, never scanned); the region's own bytes ride whole
    # after it
    assert_equal "<!-- kq:frame:v1:begin -->", bound.lines.first.chomp,
                 "the frame is the artifact's head (§S2.5)"
    region_at = bound.index(Region::BEGIN_MARKER)
    refute_nil region_at, "the region rides whole"
    assert region_at.positive?, "the region rides after the frame"
    assert_equal 1, conn[:report_citations].where(report_version_id: @version_id).count,
                 "the region contributes no ordinal: one citation for one `[^1]` in the deliverable"
    assert_equal source[:id], conn[:report_citations].where(report_version_id: @version_id).get(:source_id)

    # The bound body's headings are the machine's own render (one line per
    # bound section, D15) — the region's need-shaped text forges nothing.
    assert_equal ["## What this report is",
                  "## 1 the scope the operator accepted",
                  "### 1.1 the filed question",
                  "## Open frontier — not accepted"],
                 bound.lines.grep(/^\#{2,4} /).map(&:chomp),
                 "the only headings in the artifact are the machine's frame + render + frontier"
  end

  def test_a_need_carrying_ordinals_and_hashes_is_frozen_text_not_a_citation_or_a_refusal
    mint_quest
    chapter = ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id,
                                             position: 1, title: "the scope", state: "active")
    ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                    phase_id: synthesis_phase_id, need: HOSTILE_NEED,
                                    chapter_id: chapter)
    source = OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                              snapshot: "the cited span")

    # the draft body names ONE ordinal; the tree's need carries one too, plus a
    # transcribed-looking hash. Neither is in the draft body, so neither is scanned.
    result = draft_and_bind(body: "the prose [^1] of the section.")
    assert_includes result, "citations=1",
                    "no refusal for the region's `kb:src:abc`, and no citation for its `[^1]`"

    citations = conn[:report_citations].where(report_version_id: @version_id).select_map(:ordinal)
    assert_equal [1], citations
    assert_equal source[:id],
                 conn[:report_citations].where(report_version_id: @version_id).get(:source_id)

    bound = bound_artifact
    assert_includes bound, "kb:src:abc", "the need rides inside the frozen document as text"
    assert_equal ["## What this report is",
                  "## 1 the scope",
                  "### 1.1 a need with a newline ## a-heading [^1] and kb:src:abc",
                  "## Open frontier — not accepted"],
                 bound.lines.grep(/^\#{2,4} /).map(&:chomp),
                 "the only headings are the machine's — and it forges no heading — a JSON string is never a line (D15 collapses it)"
    # the frozen payload carries the need VERBATIM, inside the region
    payload = Region.parse(bound)
    assert_equal HOSTILE_NEED, payload[:sections].find { |s| s[:kind] == "question" }[:title]
  end

  private

  def assert_unknown_key(document, key)
    error = assert_raises(Kquest::Engine::Error) { Region.parse(wrap(document)) }
    assert_includes error.message, key.inspect,
                    "an unknown key (#{key}) at any level raises rather than being silently dropped"
    assert_includes error.message, "must bump the tag"
  end

  # A parsed document → the artifact text it came from (the two markers around a
  # pretty rendering), so a mutated document can be fed back through `parse`.
  def wrap(document)
    "#{Region::BEGIN_MARKER}\n#{JSON.pretty_generate(document)}\n#{Region::END_MARKER}"
  end

  def deep(document)
    copy = Marshal.load(Marshal.dump(document))
    yield copy
    copy
  end

  def mint_quest
    t = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = t[:user_id]
    @quest_id = t[:quest_id]
    phase = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "synthesis")
    @phase_id = phase
    session = PipelineFixtures.mint_session(conn, user_id: @user_id, quest_id: @quest_id,
                                                  phase_id: phase)
    @session = {id: session, user_id: @user_id, quest_id: @quest_id, phase_id: phase,
                model: "test-model", driver: "orchestrator"}
    @quest_id
  end

  def synthesis_phase_id = @phase_id

  def tool(name)
    Kquest::Tools.build(name, conn: conn, session: @session, ledger: nil,
                              config: Kquest::Tools::DEFAULT_CONFIG, runner: nil)
  end

  # I61 `section-drafts` (R3b): the helper drafts by ADDRESS — the world's
  # filed question contracts to section 1.1 — and returns the BIND's reply
  # (the version is minted AT the bind; its id is read after).
  def draft_and_bind(section: "1.1", body:)
    tool("report_draft").execute(section: section, deliverable: body)
    # I65 §S2.5 §G6 re-aim: the accepted set is what binds — the drafted row
    # plants an ACCEPT first (a direct accepted_at plant, R6's write)
    conn[:section_drafts].where(quest_id: @quest_id).update(accepted_at: Time.now)
    reply = tool("report_bind").execute
    @version_id = conn[:report_versions].where(quest_id: @quest_id)
                                .order(Sequel.desc(:version_seq)).first.fetch(:id)
    reply
  end

  def bound_artifact
    Kquest::Pipeline::ReadReport.call(conn: conn, report_version_id: @version_id)
  end
end

Minitest.after_run { puts "OUTLINE_REGION_OK" }
