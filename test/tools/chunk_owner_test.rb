# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/identity_fixtures"
require "kernel/sync"

# The mismatched-chunk law (BACKLOG H7 / I14 G3): the renamed class names
# the chunk's TRUE owner (staged-here / staged-elsewhere / no chunk row),
# a non-id value never reaches a uuid cast, and BOTH read tools render the
# parcel through the ONE src'd header — byte-pinned by the frozen
# ```text answer block.
class ChunkOwnerTest < Minitest::Test
  include ToolRig

  def setup
    mint
    # C1 (staged first) and C2, one chunk each.
    @source1 = mint_source(snapshot: "the first source passage bytes\n",
                           added_at: Time.now - 120)
    @c1_chunk = mint_chunks(@source1, [[0, @source1[:text].bytesize]]).first.to_s
    @source2 = mint_source(snapshot: "the second source passage bytes\n")
    @c2_chunk = mint_chunks(@source2, [[0, @source2[:text].bytesize]]).first.to_s
    @read = build_tool("source_read")
    @grep = build_tool("source_grep")
  end

  # I60 D14: the refusal carries the source's first REAL chunk ids — the
  # id is in hand at refusal time; the cell is computed from the rows.
  def first_chunks_cell(source)
    conn[:chunks].where(source_id: source[:id]).order(:ordinal).limit(3)
                 .map { |c| "#{c[:id]} (bytes [#{c[:byte_start]},#{c[:byte_end]}))" }
                 .join(", ")
  end

  # A foreign quest OF THE SAME USER (the realistic cross-quest shape —
  # the chunk rows are user-scoped, so the staged-elsewhere branch keys on
  # the missing THIS-quest staging row). Direct quests insert; the shared
  # cleanup sweeps it (quests where user_id: @user_id).
  def mint_foreign_quest
    conn[:quests].insert(handle: IdentityFixtures.handle(:quest), user_id: @user_id, topic: "chunk-owner foreign quest",
                         web_call_budget: 16, token_budget: 1_000_000,
                         spend_budget_usd: 1.0)
  end

  # (1) a C2 chunk id read under C1 → the TRUE owner: the real source urn
  # + its C-id with the re-address recipe.
  def test_mismatched_chunk_names_the_true_owner
    produced = assert_refusal("source_read", "mismatched-chunk-owner",
                              slots: {id: "chunk #{@c2_chunk}",
                                      count: "(1 chunks)",
                                      src: @source1[:urn],
                                      owner: @read.send(:chunk_owner, @c2_chunk),
                                      first_chunks: first_chunks_cell(@source1)},
                              planted: ["is not a chunk of", @source2[:urn],
                                        "(C2)", "re-address the read with src:\"C2\""]) do
      execute_tool(@read, src: "C1", chunk: @c2_chunk)
    end
    assert_equal "MISMATCHED-CHUNK-OWNER", produced.error_class
  end

  # (2) a non-id value (`chunk: "first"`, a live shape) NEVER reaches a
  # uuid cast — the no-owner branch, in-band.
  def test_non_id_value_never_reaches_a_uuid_cast
    produced = assert_refusal("source_read", "mismatched-chunk-owner",
                              slots: {id: "chunk first",
                                      count: "(1 chunks)",
                                      src: @source1[:urn],
                                      owner: @read.send(:chunk_owner, "first"),
                                      first_chunks: first_chunks_cell(@source1)},
                              planted: ["no chunk row owns this id",
                                        "copied from a SERVED parcel header"]) do
      execute_tool(@read, src: "C1", chunk: "first")
    end
    assert_equal "MISMATCHED-CHUNK-OWNER", produced.error_class
  end

  # (3) a random well-formed uuid matching no chunk row → the no-owner
  # branch too (a stale or altered id is the same first-class case).
  def test_random_uuid_is_the_no_owner_branch
    absent = SecureRandom.uuid
    assert_refusal("source_read", "mismatched-chunk-owner",
                   slots: {id: "chunk #{absent}",
                           count: "(1 chunks)",
                           src: @source1[:urn],
                           owner: @read.send(:chunk_owner, absent),
                           first_chunks: first_chunks_cell(@source1)},
                   planted: ["no chunk row owns this id"]) do
      execute_tool(@read, src: "C1", chunk: absent)
    end
  end

  # (4) the chunk EXISTS but its source is staged only in another quest →
  # the staged-elsewhere branch (uncitable here).
  def test_chunk_staged_only_in_another_quest_names_it
    foreign = mint_foreign_quest
    urn = "kb:src:#{Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10]}"
    snapshot = "the foreign-staged chunk text"
    sid = conn[:sources].insert(
      user_id: @user_id, url: "https://example.test/#{urn}",
      canonical_url: "https://example.test/#{urn}", urn: urn,
      title: "foreign-staged source", role: "citable", fetched_at: Time.now,
      snapshot_sha256: Digest::SHA256.hexdigest(snapshot),
      raw_sha256: Digest::SHA256.hexdigest(snapshot),
      snapshot_byte_count: snapshot.bytesize
    )
    conn[:quest_sources].insert(quest_id: foreign, source_id: sid, user_id: @user_id,
                                added_at: Time.now)
    strategy = PipelineFixtures.mint_strategy(conn)
    text = "the foreign-staged chunk text"
    fchunk = conn[:chunks].insert(
      source_id: sid, user_id: @user_id, strategy_id: strategy, ordinal: 1,
      text: text, byte_start: 0, byte_end: text.bytesize,
      snapshot_byte_count: text.bytesize
    ).to_s

    assert_refusal("source_read", "mismatched-chunk-owner",
                   slots: {id: "chunk #{fchunk}",
                           count: "(1 chunks)",
                           src: @source1[:urn],
                           owner: @read.send(:chunk_owner, fchunk),
                           first_chunks: first_chunks_cell(@source1)},
                   planted: ["it is a chunk of #{urn}", "staged in another quest",
                             "not this one (uncitable here)"]) do
      execute_tool(@read, src: "C1", chunk: fchunk)
    end
  end

  # (5) BOTH tools render the src'd header; the answers' first lines derive
  # from the frozen ```text answer block; urn addressing still renders the
  # C-id.
  def test_both_tools_render_the_srcd_header_matching_the_frozen_block
    answer = execute_tool(@read, src: "C1", limit: 1)
    expected_header = "chunk #{@c1_chunk} src=C1 bytes [0,#{@source1[:text].bytesize})"
    assert answer.start_with?(expected_header),
           "source_read renders the src'd header: #{answer.lines.first}"
    grep_answer = execute_tool(@grep, src: "C1", pattern: "passage")
    assert grep_answer.start_with?(expected_header),
           "source_grep renders the src'd header: #{grep_answer.lines.first}"

    # the frozen ```text answer block pins the shape, in BOTH fixtures
    frozen = Kquest::Tools::Texts.answer_block("source_read")
    assert_equal Kquest::Tools::Texts.answer_block("source_grep"), frozen,
                 "the two fixtures' ```text answer blocks are byte-identical"
    assert_equal "chunk 3f2a9c1e-7b4d-4e18-9f0a-2c8d5b6a1e94 src=C13 bytes [17240,17497)",
                 frozen.lines.first.chomp
    produced_header = expected_header
    assert_equal frozen.lines.first.chomp
                 .sub("3f2a9c1e-7b4d-4e18-9f0a-2c8d5b6a1e94", @c1_chunk)
                 .sub("C13", "C1")
                 .sub("17240,17497", "0,#{@source1[:text].bytesize}"),
                 produced_header,
                 "the produced header derives from the frozen block's first line"

    # addressing by urn renders the same C-id token
    by_urn = execute_tool(@read, src: @source1[:urn], limit: 1)
    assert by_urn.start_with?(expected_header),
           "the src token is the C-id however the model addressed the source"
  end

  # (6) the canonical call's chunk value is the PLACEHOLDER — the example
  # uuid leak is closed.
  def test_canonical_carries_the_placeholder_chunk_value
    call = Kquest::Tools::Texts.canonical_calls("source_read").first
    assert_includes call, "<chunk id copied from a served parcel header>"
  end

  # (7) the advisory-cap receipt math stays byte-precise with the LONGER
  # header (a multibyte fill: 3 bytes per char).
  def test_advisory_cap_receipt_stays_byte_precise_with_the_longer_header
    big = "ｘ" * 9000
    big_source = mint_source(snapshot: big) # C3
    chunk_id = mint_chunks(big_source, [[0, big.bytesize]]).first.to_s
    conn[:engine_config].where(key: "engine.read_slice_cap_chars").update(mode: "advisory")
    text = execute_tool(build_tool("source_read", config: Kquest::Engine.config(conn)),
                        src: "C3")
    assert_includes text, Kquest::Tools::Texts.cap_note(n: 8000, last_id: chunk_id)
    header = "chunk #{chunk_id} src=C3 bytes [0,#{big.bytesize})\n"
    assert text.start_with?(header), "the src'd header renders in the truncated answer"
    receipts = conn[:serve_receipts].where(user_id: @user_id, source_id: big_source[:id]).all
    assert_equal 1, receipts.size
    # the receipt stops at the truncated prefix's last rendered BYTE —
    # header.length grew by len(" src=C3"), so the prefix shrinks by it.
    assert_equal [0, (8000 - header.length) * 3],
                 [receipts.first[:byte_start], receipts.first[:byte_end]]
  end
end
