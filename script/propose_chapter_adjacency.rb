#!/usr/bin/env ruby
# frozen_string_literal: true

# Triage as a PROPOSAL (stage 1 step (4), operator ruling 2026-12-02): the
# model files every open question on the map beside the chapter whose answer
# hinges on it — or leaves it filed — with a one-line reason each. The
# operator reviews on the Frontier page and overrides through the file-beside
# door; nobody performs the clicks.
#
#   bundle exec ruby script/propose_chapter_adjacency.rb <quest-id>            # propose, print, write nothing
#   bundle exec ruby script/propose_chapter_adjacency.rb <quest-id> --apply    # write the model's filings
#   bundle exec ruby script/propose_chapter_adjacency.rb <quest-id> --apply --overwrite  # also over operator filings
#
# The model runs through the quest's LIVE OPERATOR SESSION (open_session! —
# the one-writer law applies: refuses while an orchestrator session holds the
# quest) via a ProviderDesk, so spend and usage are recorded like any other
# exchange. One batched completion: the whole skeleton + the whole open set.

require "bundler/setup"
require "hanami/prepare"
require "kernel/sync"
require_relative "../lib/kquest/queries/chapter_adjacency_proposer"

quest_id = ARGV.reject { |a| a.start_with?("--") }.first or abort "usage: propose_chapter_adjacency.rb <quest-id> [--apply] [--overwrite]"
apply = ARGV.include?("--apply")
overwrite = ARGV.include?("--overwrite")
conn = Kquest::App["db.gateway"].connection

quest = conn[:quests].where(id: quest_id).first or abort "no such quest"
user_row = conn[:users].where(id: quest[:user_id]).first or abort "no owner"
user = {id: user_row[:id], username: user_row[:username]}
# `operator_write`: a one-off steering write that then runs one completion per
# adjacency (I51 `briefing-pen` — the door names the contract).
session = Kquest::Ui::OperatorWrite.open_session!(conn, user: user, quest: quest, purpose: "operator_write")
provider = conn[:llm_providers].first or abort "no llm_providers row"

# The completion function: one chat step, text blocks joined, thinking dropped.
complete = lambda do |instructions:, prompt:|
  Sync do
    desk = Kquest::Engine::ProviderDesk.new(conn: conn, provider_row: provider,
            session: {id: session[:id], user_id: user[:id], quest_id: quest[:id],
                      phase_id: session[:phase_id], model: provider[:model_id]})
    begin
      chat = Fast::Completions::Chat.new(client: desk.client, model: desk.model)
      chat.with_instructions(instructions).with_max_output_tokens(32_000)
      chat.with_thinking_level(ENV.fetch("KQUEST_PROPOSER_THINKING", "low").to_sym)
      chat.add_message(Fast::Completions::Message.user(prompt))
      final = chat.step { |_ev| }
      text = Array(final.content).filter_map { |b| b[:text] if b[:type] == :text }.join
      if ENV["KQUEST_PROPOSER_DEBUG"]
        blocks = Array(final.content).map { |b| "#{b[:type]}:#{(b[:text] || b[:thinking] || '').to_s.length}" }
        warn "DEBUG blocks=#{blocks.join(' ')} stop=#{final.stop_reason.inspect} text.bytes=#{text.bytesize}"
        File.write("tmp/proposer-last.txt", Array(final.content).map { |b| b[:text] || b[:thinking] }.compact.join("\n\n---\n\n"))
      end
      text
    ensure
      desk.close
    end
  end
end

proposer = Kquest::Queries::ChapterAdjacencyProposer.new(conn: conn, complete: complete)
chapters = proposer.chapters(quest_id: quest[:id])
abort "no active chapters — propose the skeleton at the briefing first (the `propose` tool: the agent stages, the operator disposes)" if chapters.empty?

puts "#{quest_id[0, 8]}  #{chapters.size} chapter(s), #{proposer.open_needs(quest_id: quest[:id]).size} open question(s)"
proposer.on_chunk = ->(i, n, size) { puts "chunk #{i}/#{n} (#{size} needs)…" } if $stdout.tty?
proposer.on_split = ->(size) { puts "  unparseable chunk of #{size} — halving and retrying…" } if $stdout.tty?
proposals = proposer.proposals(quest_id: quest[:id])

filed = proposals.count { |p| p[:chapter_id] }
puts
puts format("%-38s %-16s %s", "claim", "chapter_position", "reason")
proposals.each do |p|
  puts format("%-38s %-6s %s", p[:entry_id][0, 8], p[:chapter_position] ? "ch.#{p[:chapter_position]}" : "filed", p[:reason])
end
unless proposer.last_rejected.empty?
  puts
  puts "rejected: #{proposer.last_rejected.map { |e, why| "#{e[0, 8]}=#{why}" }.join(', ')}"
end
puts
puts "#{proposals.size} proposals: #{filed} beside a chapter, #{proposals.size - filed} filed"

if apply
  n = proposer.apply!(quest_id: quest[:id], proposals: proposals, overwrite: overwrite)
  puts "APPLIED: #{n} entr#{n == 1 ? 'y' : 'ies'} written as model filings#{overwrite ? ' (operator filings overwritten)' : ''}"
else
  puts "DRY RUN — pass --apply to write"
end
