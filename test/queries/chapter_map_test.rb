# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../../lib/kquest/queries/chapter_map"

# ChapterMap — the frontier read the restructured console shows (stage 1 step
# (3)): the split (open / on-path / filed) and the skeleton with each
# chapter's claim rollup over chapter_claims × v_path_status and its on-path
# needs. A chapter with nothing linked reads honest zeros.
class ChapterMapTest < Minitest::Test
  include ToolRig

  def setup
    mint
    @map = Kquest::Queries::ChapterMap.new(conn: conn)
  end

  def chapter(position, title: "ch #{position}", state: "active")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, state: state, source: "test")
    conn[:chapters].where(quest_id: @quest_id, position: position).first[:id]
  end

  def claim(seq, text, terminal: nil, derives_from: [])
    id = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: seq, text: text)
    conn[:claims].where(id: id).update(terminal_type: terminal && terminal[:type], terminal_basis: terminal && terminal[:basis])
    derives_from.each_with_index { |p, i| conn[:claim_derivations].insert(user_id: @user_id, quest_id: @quest_id, claim_id: id, parent_claim_id: p, position: i + 1) }
    id
  end

  def link(chapter_id, claim_id, role: "supporting")
    conn[:chapter_claims].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: chapter_id,
                                 claim_id: claim_id, role: role)
  end

  def need(claim_id, chapter_id: nil, uncertainty: 4, relevance: 4)
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, claim_id: claim_id,
                                   need: "need #{claim_id[0, 8]} #{rand(1_000_000)}", uncertainty: uncertainty, relevance: relevance,
                                   state: "open", spawned_by_phase_id: @session[:phase_id], chapter_id: chapter_id,
                                   chapter_set_by: chapter_id ? "operator" : nil)
    conn[:frontier_entries].where(quest_id: @quest_id, claim_id: claim_id).first[:id]
  end

  T = {type: "primary-empirical", basis: "src"}.freeze

  def test_an_empty_quest_reads_an_empty_map
    m = @map.map(quest_id: @quest_id)
    assert_equal({open: 0, on_path: 0, filed: 0}, m[:split])
    assert_equal [], m[:chapters]
  end

  def test_the_split_counts_open_needs_by_adjacency_and_ignores_closed
    c = chapter(1)
    k1 = claim(1, "a claim beside")
    k2 = claim(2, "a claim filed")
    k3 = claim(3, "a claim closed")
    need(k1, chapter_id: c)
    need(k2, chapter_id: nil, uncertainty: 3)
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, claim_id: k3, need: "a closed one",
                                   uncertainty: 1, relevance: 1, state: "closed", closed_at: Time.now,
                                   closure_type: "fetch", spawned_by_phase_id: @session[:phase_id], chapter_id: c,
                                   chapter_set_by: "operator")
    m = @map.map(quest_id: @quest_id)
    assert_equal({open: 2, on_path: 1, filed: 1}, m[:split], "closed entries are not on the map")
  end

  def test_a_chapter_with_nothing_linked_reads_honest_zeros
    c = chapter(1)
    ch = @map.map(quest_id: @quest_id)[:chapters].first
    assert_equal c, ch[:id]
    assert_equal({claims: 0, intended: 0, terminal: 0, path_closed: 0, open: 0},
                 ch.slice(:claims, :intended, :terminal, :path_closed, :open))
    assert_equal [], ch[:on_path_needs]
    assert_equal "active", ch[:state]
  end

  def test_the_rollup_counts_each_chapters_links_by_closure_and_role
    c1 = chapter(1)
    c2 = chapter(2)
    terminal = claim(1, "terminal", terminal: T)
    dangling = claim(2, "dangling")
    closed_syn = claim(3, "closed synthesis", derives_from: [terminal])
    open_syn = claim(4, "open synthesis", derives_from: [dangling])
    link(c1, closed_syn, role: "intended")
    link(c1, terminal)
    link(c2, open_syn, role: "intended")
    link(c2, closed_syn)
    m = @map.map(quest_id: @quest_id)
    a, b = m[:chapters]
    assert_equal({claims: 2, intended: 1, terminal: 1, path_closed: 1, open: 0}, a.slice(:claims, :intended, :terminal, :path_closed, :open))
    assert_equal({claims: 2, intended: 1, terminal: 0, path_closed: 1, open: 1}, b.slice(:claims, :intended, :terminal, :path_closed, :open),
                 "the closed synthesis counts under BOTH chapters — its role is question-relative; the open one is the queue")
  end

  def test_on_path_needs_are_grouped_by_chapter_in_mass_order
    c1 = chapter(1)
    c2 = chapter(2)
    k1 = claim(1, "k1"); k2 = claim(2, "k2"); k3 = claim(3, "k3")
    need(k1, chapter_id: c1, uncertainty: 2, relevance: 2) # mass 4
    need(k2, chapter_id: c1, uncertainty: 5, relevance: 5) # mass 25
    need(k3, chapter_id: c2)
    m = @map.map(quest_id: @quest_id)
    assert_equal [25, 4], m[:chapters][0][:on_path_needs].map { |n| n[:mass] }
    assert_equal %i[chapter_reason chapter_set_by claim_seq depth entry_id expansion_kind mass need
                    parent_seq question_seq relevance root_chapter_id root_chapter_position
                    root_chapter_title uncertainty],
                 m[:chapters][0][:on_path_needs].first.keys.sort,
                 "I48 adds the tree position to the row the page renders"
    assert_equal 1, m[:chapters][1][:on_path_needs].size
    assert_equal({open: 3, on_path: 3, filed: 0}, m[:split])
  end

  def test_links_are_carried_per_chapter_with_provenance_and_closure_nearest_cosine_first
    c1 = chapter(1)
    t = claim(1, "terminal", terminal: T)
    syn = claim(2, "closed synthesis", derives_from: [t])
    bare = claim(3, "bare")
    conn[:chapter_claims].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: c1, claim_id: syn, role: "supporting", set_by: "model", reason: "report §1", cosine: 0.5)
    conn[:chapter_claims].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: c1, claim_id: t, role: "supporting", set_by: "model", reason: "report §1", cosine: 0.2)
    conn[:chapter_claims].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: c1, claim_id: bare, role: "intended", set_by: "operator", reason: nil, cosine: nil)
    links = @map.map(quest_id: @quest_id)[:chapters].first[:links]
    assert_equal [1, 2, 3], links.map { |l| l[:claim_seq] }, "nearest cosine first, NULL cosine last"
    assert_equal [true, false, false], links.map { |l| l[:has_terminal] }, "only the terminal claim is terminal; the synthesis is closed by derivation"
    assert_equal [false, true, false], links.map { |l| l[:path_closed] }
    assert_equal %w[model model operator], links.map { |l| l[:set_by] }
    assert_equal "intended", links.last[:role]
    assert_equal 0.2, links.first[:cosine]
  end

  def test_the_map_is_scoped_to_its_quest
    chapter(1)
    other = PipelineFixtures.mint_tenancy(conn)
    conn[:chapters].insert(user_id: other[:user_id], quest_id: other[:quest_id], position: 1, title: "elsewhere")
    assert_equal 1, @map.map(quest_id: @quest_id)[:chapters].size
    assert_equal "elsewhere", @map.map(quest_id: other[:quest_id])[:chapters].first[:title]
  ensure
    PipelineFixtures.cleanup(conn, user_id: other[:user_id]) if other
  end
end
