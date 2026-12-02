#!/usr/bin/env ruby
# frozen_string_literal: true

# Link claims to chapters as a PROPOSAL (stage 1 step (5)): cosine ranks each
# claim's top-3 chapters (a hint in the prompt), the model judges which
# chapter(s) the claim serves as evidence under, the operator reviews on the
# Frontier page (each link shows its reason) and unlinks what's wrong.
#
#   bundle exec ruby script/link_claims_to_chapters.rb <quest-id>                       # propose, print
#   bundle exec ruby script/link_claims_to_chapters.rb <quest-id> --apply               # write (skips linked claims)
#   bundle exec ruby script/link_claims_to_chapters.rb <quest-id> --apply --overwrite   # re-link everything
#   bundle exec ruby script/link_claims_to_chapters.rb <quest-id> --validate mapping.json
#       # run on ALL claims, write nothing, and score against a report's
#       # chapter→K footnotes (the truth quest's labeled skeleton)
#
# Runs through the quest's LIVE OPERATOR SESSION (one-writer law applies).

require "bundler/setup"
require "hanami/prepare"
require_relative "../lib/kquest/queries/operator_completion"
require_relative "../lib/kquest/queries/chapter_claim_linker"
require "json"
require "set"

args = ARGV.reject { |a| a.start_with?("--") }
quest_id = args[0] or abort "usage: link_claims_to_chapters.rb <quest-id> [--apply] [--overwrite] [--validate mapping.json]"
apply = ARGV.include?("--apply")
overwrite = ARGV.include?("--overwrite")
validate = ARGV.include?("--validate") ? args[1] : nil
limit = ARGV.find { |a| a.start_with?("--limit=") }&.split("=")&.last&.to_i
max_tokens = (ARGO = ARGV.find { |a| a.start_with?("--max-tokens=") }) ? ARGO.split("=").last.to_i : 12_000
conn = Kquest::App["db.gateway"].connection
quest = conn[:quests].where(id: quest_id).first or abort "no such quest"
provider = conn[:llm_providers].first or abort "no llm_providers row"
user, session = Kquest::Queries::OperatorCompletion.open_session!(conn: conn, quest: quest)
complete = Kquest::Queries::OperatorCompletion.for(conn: conn, quest: quest, user: user, session: session, provider: provider, max_tokens: max_tokens)

linker = Kquest::Queries::ChapterClaimLinker.new(conn: conn, complete: complete)
t0 = Time.now
elapsed = -> { format('%5ds', Time.now - t0) }
linker.on_chunk = ->(i, n, size) { puts "[#{elapsed.call}] chunk #{i}/#{n} (#{size} claims)…"; $stdout.flush }
linker.on_split = ->(size) { puts "[#{elapsed.call}] unparseable chunk of #{size} — halving"; $stdout.flush }

run = overwrite || validate
only_seqs = nil
if validate
  truth = JSON.parse(File.read(validate))
  only_seqs = truth.values.flatten.uniq.sort
  puts "validation: restricted to the #{only_seqs.size} report-cited claims"
end
only_seqs = only_seqs&.first(limit) if limit && only_seqs
n_claims = linker.claims(quest_id: quest[:id], overwrite: run, only_seqs: only_seqs).size
abort "no unlinked claims with embeddings — run script/embed_skeleton.rb first" if n_claims.zero?
puts "#{quest_id[0, 8]}  #{linker.chapters(quest_id: quest[:id]).size} chapters, #{n_claims} claim(s) to link#{validate ? ' (validation run, all claims)' : ''}"

result = linker.proposals(quest_id: quest[:id], overwrite: run, only_seqs: only_seqs)
links = result[:links]
by_seq = links.group_by { |l| l[:claim_seq] }

if validate
  # position → [K…]
  truth_pairs = truth.flat_map { |pos, seqs| seqs.map { |s| [pos.to_i, s] } }.to_set
  got = links.map { |l| [l[:position], l[:claim_seq]] }.to_set
  tp = (truth_pairs & got).size
  puts format("\nVALIDATION vs %s", File.basename(validate))
  puts format("  report pairs: %d   linker pairs: %d   overlap: %d", truth_pairs.size, got.size, tp)
  puts format("  recall (report pairs the linker found): %.1f%%", 100.0 * tp / truth_pairs.size)
  puts format("  precision (linker pairs the report agrees with): %.1f%%", 100.0 * tp / got.size) if got.size.positive?
  cos_top1 = links.count { |l| l[:cosine] && l[:cosine] == linker.send(:topk, l[:claim_id], quest[:id]).first&.fetch(:cosine, nil) }
  puts "  linker chose the cosine-nearest chapter for #{cos_top1} of #{links.size} links (the hint is a lead, not a verdict)"
  miss = truth_pairs - got
  puts "  sample misses: #{miss.first(8).map { |p, s| "ch.#{p}/K#{s}" }.join(' ')}" if miss.any?
else
  puts
  puts format("%-6s %-10s %s", "claim", "serves", "reason")
  by_seq.sort.each { |seq, ls| puts format("K%-5d %-10s %s", seq, ls.map { |l| "ch.#{l[:position]}" }.join(","), ls.first[:reason]) }
  puts
  puts "#{links.size} links over #{by_seq.size} claims (#{result[:considered]} considered, #{result[:considered] - by_seq.size} left unlinked)"
  puts "rejected: #{result[:rejected].map { |s, why| "K#{s}=#{why}" }.join(', ')}" unless result[:rejected].empty?
  if apply
    n = linker.apply!(quest_id: quest[:id], user_id: quest[:user_id], links: links, overwrite: overwrite)
    puts "APPLIED: #{n} links written#{overwrite ? ' (existing model links replaced)' : ''}"
  else
    puts "DRY RUN — pass --apply to write"
  end
end
