#!/usr/bin/env ruby
# frozen_string_literal: true

# Link claims to chapters from the quest's own REPORT (stage 1 step (5), the
# truth quest's labeled skeleton): the report is question-shaped — chapter n
# answers briefing question n — and every footnote is `[^k]: K<n>; E… —
# source`. Each (chapter, K) pair becomes a `chapter_claims` row:
# role supporting, set_by 'model' (the synthesis phase wrote it), reason =
# the footnote, cosine = the claim's distance to that chapter's intent
# embedding (so the ranker's view is on record next to the report's verdict).
#
#   bundle exec ruby script/link_claims_from_report.rb <quest-id> <mapping.json>           # plan
#   bundle exec ruby script/link_claims_from_report.rb <quest-id> <mapping.json> --apply   # write
#
# mapping.json: {"1": [2, 11, …], "2": [1, 2, …], …} — chapter position → K-seqs.
# Idempotent: existing (chapter, claim) pairs are left as they are.

require "bundler/setup"
require "hanami/prepare"
require "set"
require "json"

quest_id, path = ARGV.reject { |a| a.start_with?("--") }
abort "usage: link_claims_from_report.rb <quest-id> <mapping.json> [--apply]" unless quest_id && path
apply = ARGV.include?("--apply")
mapping = JSON.parse(File.read(path))
conn = Kquest::App["db.gateway"].connection
quest = conn[:quests].where(id: quest_id).first or abort "no such quest"

chapters = conn[:chapters].where(quest_id: quest[:id]).order(:position).to_a
claims = conn[:claims].where(quest_id: quest[:id]).select(:id, :quest_seq).to_a.to_h { |c| [c[:quest_seq], c[:id]] }
cos = conn[:emb_bge_m3_1024].where(target_kind: "claim").to_h { |r| [r[:claim_id], r[:embedding]] }
ch_emb = conn[:emb_bge_m3_1024].where(target_kind: "chapter").to_h { |r| [r[:chapter_id], r[:embedding]] }

pairs = []
mapping.each do |pos, seqs|
  ch = chapters.find { |c| c[:position] == pos.to_i } or (warn "no chapter #{pos}"; next)
  seqs.each do |seq|
    cid = claims[seq] or (warn "no claim K#{seq}"; next)
    pairs << [ch, seq, cid]
  end
end
existing = Set.new(conn[:chapter_claims].where(quest_id: quest[:id]).select(:chapter_id, :claim_id).to_a.map { |r| [r[:chapter_id], r[:claim_id]] })

puts "#{quest_id[0, 8]}  #{pairs.size} (chapter, claim) pairs from #{File.basename(path)}; #{existing.size} already linked"
pairs.group_by { |ch, _, _| ch[:position] }.sort.each { |pos, ps| puts format("  ch.%-2d %3d claims", pos, ps.size) }

if apply
  n = 0
  conn.transaction do
    pairs.each do |ch, seq, cid|
      next if existing.include?([ch[:id], cid])

      d = if cos[cid] && ch_emb[ch[:id]]
            rows = conn.fetch("SELECT (a.embedding <=> b.embedding) AS d FROM emb_bge_m3_1024 a, emb_bge_m3_1024 b WHERE a.claim_id = ? AND b.chapter_id = ?", cid, ch[:id]).to_a
            rows.first && rows.first[:d]&.to_f&.round(4)
          end
      conn[:chapter_claims].insert(user_id: quest[:user_id], quest_id: quest[:id], chapter_id: ch[:id], claim_id: cid,
                                   role: "supporting", set_by: "model",
                                   reason: "report §#{ch[:position]} footnote cites K#{seq}", cosine: d)
      n += 1
    end
  end
  puts "APPLIED: #{n} links written"
else
  puts "DRY RUN — pass --apply to write"
end
