# frozen_string_literal: true

require_relative "../../test_helper"
require_relative "../../support/identity_fixtures"
require_relative "../../support/orchestrator_fixtures"
require_relative "../../support/pipeline_fixtures"

# THE `kq:` GRAMMAR (I52 `report-identity`; §AC8, §S1). One module, one
# alphabet: `Kquest::Identity` owns the mint, the parse, the composed URI and
# the elided alias, and `Kquest::Pipeline::Base58` stays the only encoder.
#
# The mint arms are pure and asserted here; the RESOLVE arm needs a row, so it
# runs against the suite's own database through the shared fixtures (never a
# stubbed `conn`: the lookup's `lower()` is the property, and a double would
# agree with whatever this file wrote).
class IdentityTest < Minitest::Test
  IDENTITY = Kquest::Identity
  ALPHABET = Kquest::Pipeline::Base58::ALPHABET

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @tenancy[:user_id]) if @tenancy
  end

  # ── the mint (§AC8.1) ────────────────────────────────────────────────────

  def test_mint_shapes_every_type_from_the_codebases_one_alphabet
    Kquest::Identity::TYPES.each do |type, length|
      draws = Array.new(40) { IDENTITY.mint(type) }
      draws.each do |handle|
        assert_match(/\A#{type}-[1-9A-HJ-NP-Za-km-z]{#{length}}\z/, handle,
                     "#{type} handles are `#{type}-` plus #{length} base58 characters")
        assert_equal length, handle.split("-", 2).last.length
      end
      assert_equal draws.size, draws.uniq.size, "#{type} mints do not repeat across #{draws.size} draws"
    end
  end

  # The alphabet is the codebase's, not this module's: a handle IS the
  # `Base58.encode` rendering, truncated to the type's length. A lane that
  # re-spelled the alphabet fails here even if its strings look right.
  def test_handle_is_the_shared_encoder_truncated
    bytes = SecureRandom.bytes(32)
    assert_equal "report-#{Kquest::Pipeline::Base58.encode(bytes)[0, 10]}",
                 IDENTITY.handle(:report, entropy: bytes)
    assert_equal "chunk-#{Kquest::Pipeline::Base58.encode(bytes)[0, 12]}",
                 IDENTITY.handle(:chunk, entropy: bytes)
    IDENTITY.mint(:report).split("-", 2).last.each_char do |char|
      assert_includes ALPHABET, char
    end
  end

  def test_an_unknown_type_is_refused_and_the_message_names_the_five
    error = assert_raises(Kquest::Engine::Error) { IDENTITY.mint(:widget) }
    assert_includes error.message, "widget"
    Kquest::Identity::TYPES.each_key { |type| assert_includes error.message, type }
  end

  def test_seed_handle_is_deterministic_and_is_not_a_rendering_of_the_seed
    seed = "a0eebc99-9c0b-4ef8-bb6d-6bb9bd380a11"
    once = IDENTITY.seed_handle(:report, seed)
    assert_equal once, IDENTITY.seed_handle(:report, seed), "the seed arm is deterministic"
    refute_includes once, "a0eebc99", "the handle is minted, not a substring of the uuid it replaced"
    assert_match(/\Areport-[1-9A-HJ-NP-Za-km-z]{10}\z/, once)
    refute_equal once, IDENTITY.seed_handle(:quest, seed), "the type namespaces the seed"
    refute_equal once, IDENTITY.seed_handle(:report, "0" * 32)
  end

  def test_uuid_v7_is_a_canonical_v7_string
    5.times do
      minted = IDENTITY.uuid_v7
      assert_instance_of String, minted, "Fast::UUID.generate returns a value object; the seam returns a String"
      assert_equal "7", minted[14], "the version nibble is 7"
      assert_match(/\A[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\z/, minted)
    end
  end

  # ── compose and elide (§AC8.2) ───────────────────────────────────────────

  def test_uri_composes_with_the_colon_as_a_field_separator
    assert_equal "kq:quest-2NEpo7sxTq:report-2NEpo7sxTq",
                 IDENTITY.uri("quest-2NEpo7sxTq", "report-2NEpo7sxTq")
  end

  def test_an_elided_ancestor_is_an_empty_field
    assert_equal "kq::report-2NEpo7sxTq", IDENTITY.uri(nil, "report-2NEpo7sxTq")
    refute_includes IDENTITY.uri(nil, "report-2NEpo7sxTq"), "//"
    refute_includes IDENTITY.uri(nil, "report-2NEpo7sxTq"), "/"
  end

  # ── parse (§AC8.3) ───────────────────────────────────────────────────────

  def test_the_component_the_full_uri_and_the_elided_uri_all_parse
    assert_equal [{handle: "report-2NEpo7sxTq", type: "report", body: "2NEpo7sxTq"}],
                 IDENTITY.parse("report-2NEpo7sxTq")

    assert_equal [{handle: "quest-2NEpo7sxTq", type: "quest", body: "2NEpo7sxTq"},
                  {handle: "report-2NEpo7sxTq", type: "report", body: "2NEpo7sxTq"}],
                 IDENTITY.parse("kq:quest-2NEpo7sxTq:report-2NEpo7sxTq")

    assert_equal [{handle: nil}, {handle: "report-2NEpo7sxTq", type: "report", body: "2NEpo7sxTq"}],
                 IDENTITY.parse("kq::report-2NEpo7sxTq")
  end

  def test_malformed_text_raises_and_names_the_shape
    [
      "urn:report-2NEpo7sxTq",   # a scheme that is not the grammar's
      "kb:src:G4QeEUXJeL",       # the corpus URN's scheme
      "widget-2NEpo7sxTq",       # a type outside the five
      "report-2NEpo7sxT",        # one character short
      "report-2NEpo7sxTq0",      # one character long
      "report-2NEpo7sxT0",       # `0` is not base58
      "report-2NEpo7sxTO",       # `O` is not base58
      "report-2NEpo7sxTI",       # `I` is not base58
      "report-2NEpo7sxlq",       # `l` is not base58
      "kq",                      # a bare scheme
      "kq:",                     # a bare scheme and one empty field
      "kq::",                    # nothing named at all
      "report-"                  # an empty body
    ].each do |text|
      error = assert_raises(Kquest::Engine::Error, "#{text.inspect} must be refused") do
        IDENTITY.parse(text)
      end
      assert_includes error.message, "The grammar is", "#{text.inspect}: the message names the shape"
      assert_includes error.message, "chunk=12", "#{text.inspect}: the message names the type table"
    end
  end

  # ── resolve (§AC8.4) ─────────────────────────────────────────────────────

  # A DETERMINISTIC mint, not `IdentityFixtures.handle(:report)`: 14.9% of mints
  # contain an uppercase `L` (measured, 2980/20000), and `L`.downcase is `l` —
  # which is NOT base58. See the asymmetry test below; this arm uses a body on
  # the resolvable side so the property under test is the LOOKUP, not the draw.
  LOWER_SAFE_SEED = "lowercase-paste".freeze

  def test_a_lowercased_paste_and_the_elided_uri_both_resolve_the_same_row
    mint_report_version(seed: LOWER_SAFE_SEED)

    assert_equal @version_id, IDENTITY.report_version_for(conn, @version_id)[:id]
    assert_equal @version_id, IDENTITY.report_version_for(conn, @version_id.downcase)[:id]
    assert_equal @version_id, IDENTITY.report_version_for(conn, "kq::#{@version_id.downcase}")[:id]
    assert_equal @version_id,
                 IDENTITY.report_version_for(conn, IDENTITY.uri(@quest_handle, @version_id))[:id]

    # The other half of the case law: the handle's CASE is the mint's, so an
    # exact lookup on the lowercase paste must MISS. A lane that "fixed" the
    # case law by storing lowercase handles fails here.
    assert_nil conn[:report_versions].where(id: @version_id.downcase).first
  end

  # THE GRAMMAR'S ONE ASYMMETRY, stated rather than discovered (§AC8.3 vs
  # §AC2.2). Base58 is case-SENSITIVE over a 58-character alphabet whose
  # lowercase half omits `l`: `L` is legal and `l` is not. So a downcased paste
  # of a handle that CONTAINS `L` is not `type-b58` and is refused here — the
  # frozen `ck_report_versions_id` CHECK says the same thing, and the parser must
  # agree with the schema it feeds. `lower(id) = lower(?)` would match such a
  # paste at the database; the parser is the stricter of the two, by design.
  def test_a_lowercased_paste_of_a_handle_containing_uppercase_ell_is_refused
    handle = "report-" + "L" * 10
    error = assert_raises(Kquest::Engine::Error) { IDENTITY.parse(handle.downcase) }
    assert_includes error.message, "is not `type-b58`"
    assert_equal handle, IDENTITY.parse(handle).last[:handle], "the handle itself is legal base58"
  end

  def test_no_such_version_is_nil_and_a_quest_handle_is_refused
    assert_nil IDENTITY.report_version_for(conn, "report-#{"2" * 10}"),
               "an unknown but well-formed handle is the door's 404 class, not an exception"

    error = assert_raises(Kquest::Engine::Error) do
      IDENTITY.report_version_for(conn, "quest-#{"2" * 10}")
    end
    assert_includes error.message, "quest handle"
    assert_includes error.message, "baseline", "the refusal names the four other types this build knows"
  end

  private

  # A quest with a known handle and ONE report version, both minted through the
  # fixture helper (no hand-written address: §AC3).
  def mint_report_version(seed: nil)
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @quest_handle = conn[:quests].where(id: @tenancy[:quest_id]).get(:handle)
    phase_id = conn[:phases].insert(user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
                                    kind: "synthesis")
    session_id = PipelineFixtures.mint_session(conn, user_id: @tenancy[:user_id],
                                               quest_id: @tenancy[:quest_id], phase_id: phase_id)
    @version_id = seed ? IDENTITY.seed_handle(:report, seed) : IdentityFixtures.handle(:report)
    conn[:report_versions].insert(
      id: @version_id, user_id: @tenancy[:user_id], quest_id: @tenancy[:quest_id],
      version_seq: 1, synthesis_phase_id: phase_id, created_session_id: session_id,
      model: "test-model",
      body_blob_key: IdentityFixtures.body_key(conn, quest_id: @tenancy[:quest_id],
                                                     report_handle: @version_id, version_seq: 1),
      body_sha256: "c" * 64, quest_fingerprint: "a" * 64
    )
  end
end

Minitest.after_run { puts "KQ_GRAMMAR_OK" }
