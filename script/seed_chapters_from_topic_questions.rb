#!/usr/bin/env ruby
# frozen_string_literal: true

# Seed the skeleton (chapters) for every quest that carries briefing
# `topic_questions` and has no chapters yet — stage 1 step (2) of the quest
# restructure. One chapter per topic question, in briefing order; the whole
# question is the chapter's `intent`, its first sentence the `title`.
#
# One-off backfill: after this the operator owns chapters (the seed is
# idempotent — a quest that already has chapters is skipped, so re-running
# never duplicates and never overwrites an operator's edits).
#
#   bundle exec ruby script/seed_chapters_from_topic_questions.rb          # plan only (dry run)
#   bundle exec ruby script/seed_chapters_from_topic_questions.rb --apply  # write

require "bundler/setup"
require "hanami/prepare"
require_relative "../lib/kquest/queries/chapter_seed"

conn = Kquest::App["db.gateway"].connection
apply = ARGV.include?("--apply")
seeder = Kquest::Queries::ChapterSeed.new(conn: conn)

phases_with_questions = conn[:phases]
  .where(Sequel.pg_jsonb_op(:result).has_key?("topic_questions"))
  .select(:quest_id)
quests = conn[:quests].where(id: phases_with_questions).select(:id, :user_id).order(:created_at).to_a

puts(apply ? "APPLY MODE — writing" : "DRY RUN — pass --apply to write")
puts

quests.each do |q|
  tag = q[:id].to_s[0, 8]
  if seeder.seeded?(quest_id: q[:id])
    puts "#{tag}  already seeded — skipped"
    next
  end
  rows = seeder.plan(quest_id: q[:id])
  puts "#{tag}  #{rows.length} chapter(s)"
  rows.each { |r| puts format("  %2d. %s", r[:position], r[:title]) }
  next unless apply

  res = seeder.seed!(quest_id: q[:id], user_id: q[:user_id])
  puts "      → inserted #{res[:chapters]}"
end
