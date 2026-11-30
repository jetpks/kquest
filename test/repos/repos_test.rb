# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"

# G2: CRUD round-trips and finders on the surviving repo.
class ReposTest < Minitest::Test
  def conn
    @conn ||= Kquest::App["db.gateway"].connection
  end

  # The GLOBAL-view setup discipline (OrchestratorFixtures.sweep_all — the
# substrate action tests' own law): this test's view is the whole users
# table, so its setup sweeps the whole reverse-FK chain, never a bare
# `users.delete`. The bare delete was a pre-existing isolation defect the
# 2026-11-30 round-robin grouping shift exposed nondeterministically: a
# worker-mate's transiently-live quest row (its teardown lands later in
# the order) made every setup die on fk_quests_user — 1-in-3 seeds RED on
# worker 7, green on re-run, the classic order-dependent shape. The sweep
# is robust to ANY leftover, whatever its source (the leaker itself is
# backlogged for its own diagnosis pass).
  def setup
    Faker::Internet.unique.clear
    Faker::Number.unique.clear
    OrchestratorFixtures.sweep_all(conn)
  end

  def users_repo = Kquest::Repos::UsersRepo.new

  def make_user(overrides = {})
    Factory[:user, **overrides]
  end

  # --- UsersRepo -----------------------------------------------------------

  def test_users_crud_round_trip
    user = make_user
    # The unified tenant root: uuid PK (I01 law), not the substrate's Integer.
    assert_match(/\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i,
                 user.id.to_s)
    assert_equal user.username, users_repo.by_pk(user.id).username
    # update
    users_repo.update(user.id, name: "Updated Name")
    assert_equal "Updated Name", users_repo.by_pk(user.id).name
    # delete
    users_repo.delete(user.id)
    assert_nil users_repo.by_pk(user.id)
  end

  def test_users_by_github_uid
    user = make_user
    found = users_repo.by_github_uid(user.github_uid)
    refute_nil found
    assert_equal user.id, found.id
  end

  def test_users_by_github_uid_returns_nil_for_unknown
    assert_nil users_repo.by_github_uid("no-such-uid")
  end
end
