# frozen_string_literal: true

module Kquest
  module Ui
    # The budget columns' ceilings, read from the LIVE catalog — never a Ruby
    # list (the `OperatorWrite.thetas` precedent, the θ catalog reader this
    # tree carries since I47; originally I01 DR-26): a budget the
    # database would refuse is the action layer's teaching 422, never a 500
    # (I01 DR-27 — the upper-bound twin of the I17 Part 8 ruling, "a negative
    # budget is the 422's teaching line, never a DB CHECK 500").
    #
    # The incident this closes: `POST /quests → 500` on 2026-12-03 19:02:54,
    # `PG::NumericValueOutOfRange: integer out of range` at the INSERT — the
    # operator typed a token budget past the int4 wall. The column is now
    # bigint (migration 20261204020000); the ceiling is whatever the column
    # IS, so a later widening needs no edit here.
    module BudgetCap
      # The PostgreSQL integer family's ceilings by `information_schema`
      # data_type — the catalog's own vocabulary.
      CEILING_BY_TYPE = {
        "integer" => 2_147_483_647,
        "bigint"  => 9_223_372_036_854_775_807
      }.freeze

      class << self
        # The column's own ceiling: `information_schema.columns.data_type` for
        # `quests.<name>` mapped through CEILING_BY_TYPE. A column outside the
        # family raises KeyError — loudly, at the call site, never a silent
        # "unbounded".
        def ceiling(conn, name)
          type = conn.fetch("SELECT data_type FROM information_schema.columns " \
                            "WHERE table_schema = 'public' AND table_name = 'quests' " \
                            "AND column_name = ?", name.to_s).first.fetch(:data_type)
          CEILING_BY_TYPE.fetch(type)
        end

        # The teaching line — names the ceiling so the operator knows the wall.
        def refusal(name, ceiling) = "#{name} must not exceed #{ceiling} (the column's ceiling)"
      end
    end
  end
end
