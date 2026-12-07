#!/usr/bin/env ruby
# frozen_string_literal: true

# EMBED THE SKELETON (stage 1 step (5); operator 2026-12-02: "embed
# everything we can"): the quest's claims, its OPEN needs, and its chapters —
# the three things above the I03 chunk floor — so cosine can rank "closest
# related" before any model confirms. Idempotent on text.
#
#   OPENROUTER_API_KEY=… bundle exec ruby script/embed_skeleton.rb <quest-id>           # plan only
#   OPENROUTER_API_KEY=… bundle exec ruby script/embed_skeleton.rb <quest-id> --apply   # embed
#
# The key is the registry's `env:OPENROUTER_API_KEY` (bge-m3 via OpenRouter);
# ~1,700 texts ≈ 650k tokens. One embed_jobs row per kind carries the run.

require "bundler/setup"
require "hanami/prepare"
require "kernel/sync"
require_relative "../lib/kquest/queries/skeleton_embedder"

quest_id = ARGV.reject { |a| a.start_with?("--") }.first or abort "usage: embed_skeleton.rb <quest-id> [--apply]"
apply = ARGV.include?("--apply")
conn = Kquest::App["db.gateway"].connection
quest = conn[:quests].where(id: quest_id).first or abort "no such quest"

bridge = Kquest::Queries::EmbedBridge.new(conn: conn, config: Kquest::Engine.config(conn))
embedder = Kquest::Queries::SkeletonEmbedder.new(conn: conn, bridge: bridge)
plan = embedder.plan(quest_id: quest[:id])

puts "#{quest_id[0, 8]}  model #{bridge.model_row[:slug]} (#{bridge.dimensions}d)"
plan.each { |kind, targets| puts format("  %-13s %4d to embed", kind, targets.size) }
total = plan.values.sum(&:size)
puts "#{total} text(s) pending" 

if apply && total.positive?
  user_row = conn[:users].where(id: quest[:user_id]).first
  # `operator_write`: a one-off steering write that then runs the embedding
  # batches through the operator session (I51 `briefing-pen` — the door names
  # the contract, and this one is not a conversation).
  session = Kquest::Ui::OperatorWrite.open_session!(conn, user: {id: user_row[:id], username: user_row[:username]}, quest: quest, purpose: "operator_write")
  n = Sync do
    embedder.embed!(quest_id: quest[:id], user_id: quest[:user_id], session: session,
                    on_batch: ->(kind, i, tot, size) { puts "  #{kind} batch #{i}/#{tot} (#{size})…" })
  end
  puts "APPLIED: " + n.map { |k, v| "#{k}=#{v}" }.join(" ")
else
  puts "DRY RUN — pass --apply to embed" unless total.zero?
end
