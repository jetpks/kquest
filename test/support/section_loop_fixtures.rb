# frozen_string_literal: true

require "json"
require "stringio"
require_relative "orchestrator_fixtures"

# THE SECTION-LOOP RIG (I66 `continuous-acceptance` — the seat's reference, AS CODE).
# Module functions over an explicit tenancy `{user_id:, quest_id:}`: a real chapter,
# real questions (each with an ANCHORED, typed-terminal claim — decompose is not
# zeros-exempt), real draft rows, real phase rows. Deterministic keys (never rand).
# NO clock wait anywhere: caps are seeded values read LOW.
module SectionLoopFixtures
  module_function

  BANDS = %w[settle corroborate explore survey decompose].freeze

  def quest(conn, theta: "balanced", stop: "scope-complete", web: 16)
    t = OrchestratorFixtures.mint_tenancy(conn, theta: theta, stop: stop, web_call_budget: web)
    t[:chapter_id] = conn[:chapters].insert(user_id: t[:user_id], quest_id: t[:quest_id], position: 1,
                                            title: "the chapter title", state: "active", source: "loop")
    t
  end

  def runner(conn)
    Kquest::Orchestrator::PhaseRunner.new(conn: conn, publisher: nil, stderr: StringIO.new,
                                          supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn))
  end

  def phase(conn, t, kind, state: "complete", result: nil, at: Time.now - 600)
    id = conn[:phases].insert(
      user_id: t[:user_id], quest_id: t[:quest_id], kind: kind,
      round_no: conn[:phases].where(quest_id: t[:quest_id], kind: kind).count + 1,
      attempt_no: 1, state: state, started_at: state == "pending" ? nil : at,
      ended_at: state == "complete" ? at + 60 : nil, created_at: at,
      result: result ? Sequel.lit("?::jsonb", JSON.generate(result)) : nil
    )
    conn[:phases].where(id: id).first
  end

  # A question under the quest's chapter (or under `parent:`), its claim anchored.
  def question(conn, t, state: "open", parent: nil, at: Time.now - 50, need: nil, chapter_id: nil)
    seq = conn[:claims].where(quest_id: t[:quest_id]).max(:quest_seq).to_i + 1
    cid = conn[:claims].insert(user_id: t[:user_id], quest_id: t[:quest_id], quest_seq: seq,
                               text: "loop claim ##{seq}",
                               urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(Digest::SHA256.digest("#{t[:quest_id]}-#{seq}"))[0, 10],
                               terminal_type: "primary-empirical", terminal_basis: "loop fixture")
    id = conn[:frontier_entries].insert(
      user_id: t[:user_id], quest_id: t[:quest_id], claim_id: cid,
      need: need || "loop question ##{seq}", uncertainty: 3, relevance: 3, state: state,
      spawned_by_phase_id: phase(conn, t, "decompose", at: at - 100)[:id],
      chapter_id: parent ? nil : (chapter_id || t[:chapter_id]), chapter_set_by: parent ? nil : "operator",
      parent_id: parent && parent[:id], expansion_kind: parent ? "refinement" : nil,
      expansion_set_by: parent ? "model" : nil, expansion_reason: parent ? "a descent" : nil,
      opened_at: at, closed_at: state == "closed" ? at + 1 : nil,
      closure_type: state == "closed" ? "internal" : nil
    )
    snapshot = "loop anchor bytes ##{seq}".ljust(64, ".")
    source = OrchestratorFixtures.mint_source(conn, user_id: t[:user_id], quest_id: t[:quest_id],
                                              snapshot: snapshot)
    evidence_id = conn[:evidence].insert(user_id: t[:user_id], quest_id: t[:quest_id],
                                         source_id: source.fetch(:id), reading: "the anchor",
                                         byte_start: 0, byte_end: 8, snapshot_byte_count: snapshot.bytesize)
    conn[:evidence_edges].insert(user_id: t[:user_id], quest_id: t[:quest_id], evidence_id: evidence_id,
                                 relation: "supports", claim_id: cid, position: 1)
    conn[:frontier_entries].where(id: id).first
  end

  def close!(conn, question_row)
    conn[:frontier_entries].where(id: question_row[:id])
        .update(state: "closed", closed_at: Time.now, closure_type: "internal")
  end

  def draft(conn, t, question_row, deliverable:, accepted: false, stage_key: nil)
    id = conn[:section_drafts].insert(
      user_id: t[:user_id], quest_id: t[:quest_id],
      section_question_id: stage_key ? nil : question_row[:id], stage_key: stage_key,
      deliverable: deliverable, revision: 1, accepted_at: accepted ? Time.now : nil
    )
    conn[:section_drafts].where(id: id).first
  end

  def reader(conn, t) = Kquest::Queries::DraftableSections.new(conn: conn).call(quest_id: t[:quest_id], user_id: t[:user_id])
  def carrier(conn, phase_row, key = "section_review")
    text = conn[:phases].where(id: phase_row[:id]).get(Sequel.lit("result::text"))
    text ? JSON.parse(text)[key] : nil
  end
  def marker(conn, phase_row)
    text = conn[:phases].where(id: phase_row[:id]).get(Sequel.lit("result::text"))
    text ? JSON.parse(text)["stop"] : nil
  end
  def newest(conn, t) = conn[:phases].where(quest_id: t[:quest_id]).order(Sequel.desc(:id)).first
  def pending(conn, t) = conn[:phases].where(quest_id: t[:quest_id], state: "pending").to_a
  def config(conn, r, t) = r.send(:read_config, conn[:quests].where(id: t[:quest_id]).first)
  def boundary(conn, r, t, phase_row, event: "phase_complete")
    r.evaluate_boundary(quest: conn[:quests].where(id: t[:quest_id]).first,
                        phase: conn[:phases].where(id: phase_row[:id]).first,
                        config: config(conn, r, t), event: event)
  end
  # The ONE reader's matched row for a boundary (never a second guard copy).
  def matched_exit(conn, r, t, phase_row, event: "phase_complete")
    r.send(:boundary_read, quest: conn[:quests].where(id: t[:quest_id]).first,
                            phase: conn[:phases].where(id: phase_row[:id]).first,
                            config: config(conn, r, t), event: event)[:matched_row]&.fetch(:phase_kind_exit)
  end
  def live_table(conn) = conn[:phase_transitions].order(:ordinal).to_a
  def cleanup(conn, t) = OrchestratorFixtures.cleanup(conn, user_id: t[:user_id])
end
