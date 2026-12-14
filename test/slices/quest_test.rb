# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/identity_fixtures"

# The quest slice: the fourteen pinned relation keys (tenancy chain, the I06
# CONFIG TABLES, ladder_passes, and the lineage/visibility views).
class SlicesQuestTest < Minitest::Test
  def conn
    @conn ||= Kquest::App["db.gateway"].connection
  end

  def slice
    @slice ||= Kquest::App.slices.to_a.find { |s| s.slice_name.to_s == "quest" }
  end

  def rom
    @rom ||= slice["db.rom"]
  end

  def test_slice_boots
    refute_nil slice
  end

  def test_pinned_relations_resolve_and_count
    %w[quests phases sessions tool_calls usage_events quest_lifecycle_events
       quest_lineage workspaces workspace_members resource_grants
       resource_visibility ladder_passes].each do |key|
      count = rom.relations[key].count
      assert count >= 0, "relation #{key} did not resolve"
    end
  end

  def test_quests_repo_round_trip
    user_id = SecureRandom.uuid
    conn[:users].insert(
      id: user_id, handle: "gh-quest-test", github_uid: "quest-test-uid",
      username: "quest-test", created_at: Time.now, updated_at: Time.now
    )
    quest_id = SecureRandom.uuid
    conn[:quests].insert(
      handle: IdentityFixtures.handle(:quest),
      id: quest_id, user_id: user_id, topic: "quest slice round-trip",
      web_call_budget: 1, token_budget: 1, spend_budget_usd: 0
    )
    found = slice["repos.quests_repo"].by_pk(quest_id)
    refute_nil found, "QuestsRepo#by_pk did not find the row"
    assert_equal "active", found.state
  ensure
    conn[:quests].where(id: quest_id).delete
    conn[:users].where(id: user_id).delete
  end

  # THE ROUTING LAW AS CODE (the retired repo/table): the frozen ordinals
  # replay exactly — 108 landed numbers minus the four shadowed rows 57–60 —
  # with ordinal order the priority law (I21's wildcards-last included; the
  # entry edge still opens on `briefing-init`).
  def test_the_routing_law_replays_the_landed_ordinal_order
    ordinals = Kquest::Routing::RULES.map(&:ordinal)
    assert_equal 104, Kquest::Routing::RULES.size
    assert_equal ordinals, ordinals.sort, "RULES are stored in ordinal order"
    assert_equal (1..56).to_a + (61..108).to_a, ordinals
    assert_equal "briefing-init", Kquest::Routing::RULES.first.from
    assert_equal 1, Kquest::Routing::RULES.first.ordinal
    assert_equal 108, Kquest::Routing::RULES.last.ordinal
  end

  # THE RETIRED REPO'S PROBES, RE-AIMED AT THE CODE: the deleted repo test's
  # spot reads replay as Rule readers — the remediated return at 94, the
  # build's budget pause at 56, and the wildcard block's lead pair (the
  # graph_invalid route, then the loud stop).
  def test_the_retired_repo_probes_replay_as_rules
    rules = Kquest::Routing::RULES
    assert_equal "remediated-return", rules.find { |r| r.ordinal == 94 }.exit,
                 "the remediated return stands at its landed ordinal"
    budget = rules.find { |r| r.ordinal == 56 }
    assert_equal %w[decompose paused], [budget.from, budget.to],
                 "a budget crossing in the build pauses (pause-and-present)"
    route = rules.find { |r| r.ordinal == 100 }
    assert_equal "graph_invalid", route.event, "the route row leads the wildcard block"
    assert_equal "remediate", route.to, "… routing a fresh remediate round"
    assert_equal "stopped", rules.find { |r| r.ordinal == 101 }.to,
                 "the loud stop follows the route row"
  end

  # THE STOP RULES' KEY IS CODE NOW (the retired table's new home): the
  # nineteen landed ids, and the vocabulary closes over the SAME frozen
  # array — one home, never two.
  def test_the_stop_rules_key_is_code
    assert_equal ("SR-01".."SR-19").to_a, Kquest::Routing::StopRules::IDS,
                 "the nineteen stop rules' ids, as code"
    assert_same Kquest::Routing::StopRules::IDS, Kquest::Routing::Vocabulary::STOP_RULE_IDS,
                "the vocabulary closes over the stop rules' ONE frozen array"
  end

  # THE VISIBILITY KEYS (I02 R-025, as the slice reads them): the aggregated
  # view serves the four keys, a granted source appears with its effective
  # scope, and a source with no grant row appears NOWHERE (absence = private).
  def test_the_resource_visibility_keys_are_served
    assert_equal %i[resource_kind resource_id owner_user_id effective_scope],
                 conn[:v_resource_visibility].columns,
                 "the four visibility keys, in the landed order"
    user_id = SecureRandom.uuid
    conn[:users].insert(id: user_id, handle: "gh-visibility-keys", github_uid: "vis-keys-uid",
                        username: "visibility-keys", created_at: Time.now, updated_at: Time.now)
    quest_id = SecureRandom.uuid
    conn[:quests].insert(id: quest_id, handle: IdentityFixtures.handle(:quest), user_id: user_id,
                         topic: "visibility keys", web_call_budget: 1, token_budget: 1,
                         spend_budget_usd: 0)
    source = ->(name) {
      conn[:sources].insert(user_id: user_id, url: "https://example.test/#{name}",
                            canonical_url: "https://example.test/#{name}",
                            urn: "kb:src:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10],
                            title: name, role: "citable",
                            fetched_at: Time.now.floor(6),
                            snapshot_sha256: Digest::SHA256.hexdigest(name),
                            raw_sha256: Digest::SHA256.hexdigest("raw-#{name}"),
                            snapshot_byte_count: 4)
    }
    granted = source.call("granted")
    private_source = source.call("private")
    conn[:quest_sources].insert(quest_id: quest_id, source_id: granted, user_id: user_id)
    conn[:quest_sources].insert(quest_id: quest_id, source_id: private_source, user_id: user_id)
    conn[:resource_grants].insert(owner_user_id: user_id, source_id: granted, is_public: true)
    row = conn[:v_resource_visibility].where(resource_id: granted).first
    refute_nil row, "the granted source appears in the view"
    assert_equal "source", row[:resource_kind], "sources are the one mechanism, today"
    assert_equal "public", row[:effective_scope], "a public grant aggregates to public"
    assert_empty conn[:v_resource_visibility].where(resource_id: private_source),
                 "absence is private — no grant row, no visibility row"
  ensure
    if user_id
      conn[:resource_grants].where(owner_user_id: user_id).delete
      conn[:quest_sources].where(user_id: user_id).delete
      conn[:sources].where(user_id: user_id).delete
      conn[:quests].where(user_id: user_id).delete
      conn[:users].where(id: user_id).delete
    end
  end
end
