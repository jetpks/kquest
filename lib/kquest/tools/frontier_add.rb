# frozen_string_literal: true

# The stance vocabulary is read at CLASS-BODY time (the parameter enum), so
# the tree reader is required rather than autoloaded (the queries' own
# require_relative pattern: chapter_map -> chapter_coverage). The ONE
# staged-question writer rides `ProposalCommon` (I59 §S1.4: the rival
# staging shares `propose`'s insert site and pace).
require_relative "../queries/question_tree"
require_relative "proposal_common"

module Kquest
  module Tools
    # Pose a question on the scored work queue (I05 §2 / L4): need (NAMES the
    # underlying study — authors, year, venue), uncertainty and relevance
    # 1–5. The queue is computed-order (uncertainty × relevance desc) — never
    # re-add what is already open (uq_frontier_open_per_claim). The insert is
    # CONFLICT-IDEMPOTENT (I09): bare `ON CONFLICT DO NOTHING` — the one legal
    # single-clause shape, both arbiters being dedup semantics (uq_frontier_need,
    # ANY state; the partial uq_frontier_open_per_claim; the table's remaining
    # uniques are id-based). The two open-state pre-checks render first under
    # any serial order; the conflict path is the insurance: a CLOSED need
    # re-posed passes the open-only pre-checks and lands on uq_frontier_need
    # (a raw blow before I09, reachable single-threaded) — the loser triages
    # by re-read (an open entry for the same claim → frontier-re-add; else
    # the any-state need row → duplicate-need) and refuses in-band.
    #
    # THE QUESTION TREE (I48 `question-tree`; BRIEF §3, §5, §6 L20). A
    # question's TREE POSITION comes from the three anchors, at least one of
    # which every pose names:
    #
    #   claim=            — the subject claim (`K<n>` / urn) the question is
    #                       ABOUT. OPTIONAL now: a descent is about its parent
    #                       question and a root-level sub-question may be about
    #                       nothing but its chapter.
    #   parent=           — the parent QUESTION (`Q<n>`): the agent's own
    #                       promotion (BRIEF §5 — a sub-question the question's
    #                       path requires IS the work, not new scope). Requires
    #                       `expansion=` (aspect | refinement | rival) and
    #                       `reason=` (the one-line why), recorded on the CHILD
    #                       with `expansion_set_by=model`. A descent inherits
    #                       its branch's chapter by the walk; it is never filed
    #                       itself.
    #   chapter_position= — a ROOT-LEVEL filing (I05 DR-16): the question is
    #                       opened ALREADY FILED beside the chapter whose answer
    #                       hinges on it. REFUSED with `parent=` — a descent
    #                       inherits its root's chapter, and one question has
    #                       exactly one tree position (`ck_frontier_parent_exclusive`).
    #
    # A question that hangs off nothing at all is not posed (the `no-anchor`
    # refusal names all three). The pre-checks stay CLAIM-relative and are
    # skipped when no claim is named; `uq_frontier_need` (quest_id, need) is
    # the dedup law that remains for a claim-less pose — the landed
    # `duplicate-need` refusal, unchanged.
    #
    # `reason=` (optional) without `parent=` is still the FILING's audit
    # trail; omitted, the provenance sentence names the pose.
    class FrontierAdd < Base
      include ProposalCommon

      tool_name "frontier_add"

      parameters do
        {"type" => "object",
         "properties" => {
           "claim" => {"type" => "string"},
           "need" => {"type" => "string"},
           "uncertainty" => {"type" => "integer", "minimum" => 1, "maximum" => 5},
           "relevance" => {"type" => "integer", "minimum" => 1, "maximum" => 5},
           "parent" => {"type" => "string"},
           "expansion" => {"type" => "string", "enum" => Kquest::Queries::QuestionTree::EXPANSIONS},
           "chapter_position" => {"type" => "integer", "minimum" => 1},
           "reason" => {"type" => "string"}
         },
         "required" => %w[need uncertainty relevance]}
      end

      def mutates? = true

      def execute(**args)
        # The CLAIM first, exactly as before (the base's refusal order is a
        # landed law: an unknown alias is the first thing wrong). Skipped when
        # no claim is named — a claim is optional now.
        claim = args.key?(:claim) ? find_node!(args[:claim], tool: "frontier_add", param: :claim) : nil

        # The anchors (BRIEF §3): at least one of claim / parent /
        # chapter_position — a question that hangs off nothing is not posed.
        # Checked before the scores, because a call carrying none of them is
        # not a pose at all (the live audit row #6 shape: the whole call
        # wrapped as a `fields:` JSON string names no anchor in any slot).
        unless args.key?(:claim) || args.key?(:parent) || args.key?(:chapter_position)
          refuse("frontier_add", "no-anchor", aliases: "claim=<K-alias>, parent=<Q-alias>, " \
                                                  "chapter_position=<N>")
        end

        u = args[:uncertainty]
        r = args[:relevance]
        unless u.is_a?(Integer) && r.is_a?(Integer) && u.between?(1, 5) && r.between?(1, 5)
          refuse("frontier_add", "score-range")
        end

        # A STANCE DESCRIBES AN EDGE (I49 `contracted-outline` S7.2; I56 §S7.2):
        # a stance named with NEITHER a parent NOR a chapter filing is refused
        # HERE — the MAP-ROOT pose, the one shape the three-arm CHECK gives no
        # triple (`ck_frontier_expansion_provenance`'s first arm). Before I49
        # the argument was silently DROPPED at the insert; since I56 the two
        # edge shapes (a descent, parent=; a root filing, chapter_position=)
        # both carry the stance, so this class fires only on the map root.
        if args.key?(:expansion) && !args.key?(:parent) && !args.key?(:chapter_position)
          refuse("frontier_add", "expansion-without-parent", got: args[:expansion].to_s)
        end

        # The parent question first (it decides whether a chapter may be
        # named at all), then the chapter (the structural referent), then the
        # claim — the `frontier_file` order, extended by one.
        parent = args.key?(:parent) ? find_question!(args[:parent], tool: "frontier_add", param: :parent) : nil
        if parent && parent.fetch(:state) != "open"
          refuse("frontier_add", "parent-closed", alias: question_alias(parent),
                 state: parent.fetch(:state))
        end
        if parent && args.key?(:chapter_position)
          refuse("frontier_add", "parent-and-chapter", alias: question_alias(parent),
                 chapter: args[:chapter_position].to_s)
        end

        # The stance is required on BOTH edge shapes — with `parent=` (the
        # descent, landed) and with `chapter_position=` (the root filing,
        # I56 §S7.2, whose reason law fires AFTER the agent gate below) — and
        # REFUSED without an edge by `expansion-without-parent` (above). The
        # DDL's `ck_frontier_expansion_provenance` is the row-level backstop,
        # and the tool teaches before the write.
        stance = resolve_stance!(args) if args.key?(:expansion) && (parent || args.key?(:chapter_position))
        if parent && !args.key?(:reason)
          refuse("frontier_add", "expansion-reason-required", alias: question_alias(parent))
        end
        reason = args[:reason].to_s.strip
        if parent && reason.empty?
          refuse("frontier_add", "expansion-reason-required", alias: question_alias(parent))
        end

        chapter = resolve_chapter!(args)

        if claim && conn[:frontier_entries].where(quest_id: quest_id, claim_id: claim[:id],
                                                  state: "open").first
          refuse("frontier_add", "frontier-re-add", alias: claim_alias(claim))
        end

        need = args[:need].to_s
        if (existing = conn[:frontier_entries].where(quest_id: quest_id, need: need, state: "open").first)
          refuse("frontier_add", "duplicate-need",
                 located: "\"#{need}\" on #{entry_ref(existing)}")
        end

        # THE STANCE'S SETTER IS THE SESSION'S DRIVER (I56 §S7.2c) on both
        # edge shapes — an operator-driver session records the operator's own
        # stance; any other session records the model's. The filing's
        # `chapter_set_by: "model"` literal is LANDED and not moved (§S10).
        setter = session[:driver] == "operator" ? "operator" : "model"
        filing = if chapter
                   base = {chapter_id: chapter[:id], chapter_set_by: "model",
                           chapter_reason: reason.empty? ? "posed beside chapter #{chapter.fetch(:position)}" : reason}
                   # the ROOT FILING records the stance it chose (migration 43's
                   # third arm) — with `reason=` REQUIRED for a stanced filing
                   # (§S7.2b: AFTER the agent gate, so the agent's fault is
                   # `addition-is-a-proposal`, never the reason)
                   if args.key?(:expansion)
                     base.merge(expansion_kind: stance, expansion_set_by: setter,
                                expansion_reason: reason)
                   else
                     base
                   end
                 else
                   {}
                 end
        descent = if parent
                    {parent_id: parent.fetch(:id), expansion_kind: stance,
                     expansion_set_by: setter, expansion_reason: reason}
                  else
                    {}
                  end
        # THE AGENT'S CONSTRAINT (I50 `proposal-unit`; BRIEF §6 L20). A NEW
        # question filed beside an accepted chapter is SCOPE: the moment it is
        # open it is owed (L3), so in a session that is not the operator's it
        # is a PROPOSAL and not a pose. The refusal sits after the whole
        # landed order (claim → no-anchor → score-range →
        # expansion-without-parent → parent → stance → chapter → claim), so no
        # landed class changes its meaning; the DESCENT (`parent=`, with its
        # stance and why) stays the agent's own work and a claim-anchored pose
        # with no chapter stays the map.
        if chapter && session[:driver].to_s != "operator"
          refuse("frontier_add", "addition-is-a-proposal", chapter: chapter.fetch(:position),
                 call: "propose question=\"…\" chapter_position=#{chapter.fetch(:position)} " \
                       "expansion=aspect|refinement|rival reason=\"…\" operator_asked=false")
        end
        # §S7.2(b): the stanced FILING's reason law — AFTER `addition-is-a-
        # proposal`, which keeps its landed position and still fires for an
        # agent regardless of the stance's completeness (the agent's fix is
        # `propose`); an operator-driver session must give the stance its why.
        if chapter && args.key?(:expansion) && !args.key?(:reason)
          refuse("frontier_add", "expansion-reason-required", alias: "ch.#{chapter.fetch(:position)}")
        end
        if chapter && args.key?(:expansion) && reason.empty?
          refuse("frontier_add", "expansion-reason-required", alias: "ch.#{chapter.fetch(:position)}")
        end

        # A RIVAL IS NEVER A FILING (I59 `rivals` §S1.4; R4 — the operator's
        # principle: tools accept the model's natural shape before they teach).
        # L23 as amended: a rival is its own proposal at any θ and is counted,
        # never owed — so `parent=` + `expansion=rival` STAGES the same
        # `proposed` row `propose` stages, through the ONE writer
        # (`ProposalCommon#stage_child_proposal!`), under the ONE pace: the
        # operator's hand is not paced, the agent's is, and the count is over
        # rows, whichever verb staged them. The operator disposes of it —
        # nothing owes it until then. The branch sits AFTER every landed
        # pre-check (claim → no-anchor → score-range → expansion-without-
        # parent → parent → stance → chapter → claim) and BEFORE the insert,
        # so no landed class changes its meaning; `aspect`/`refinement`
        # descents are unchanged — the work, filed open below.
        if parent && args[:expansion] == "rival"
          enforce_pace!("propose", operator_asked: session[:driver] == "operator")
          entry_id = stage_child_proposal!(need, parent, stance, reason, setter: setter)
          return staged_reply(entry_id)
        end

        id = conn[:frontier_entries].insert_conflict(do_nothing: true).insert(
          user_id: user_id, quest_id: quest_id, claim_id: claim && claim[:id], need: need,
          uncertainty: u, relevance: r, state: "open", spawned_by_phase_id: phase_id,
          **filing, **descent
        )
        # The conflict triage (the pre-checks missed — a racing sibling, or
        # the closed-need re-pose the open-only pre-checks cannot see):
        # (a) an OPEN entry for the same claim → frontier-re-add;
        # (b) else the ANY-state entry with the same need → duplicate-need
        # (the survivor's own address supplies the located alias).
        if id.nil?
          if claim && conn[:frontier_entries].where(quest_id: quest_id, claim_id: claim[:id],
                                                    state: "open").first
            refuse("frontier_add", "frontier-re-add", alias: claim_alias(claim))
          end
          existing = conn[:frontier_entries].where(quest_id: quest_id, need: need).first
          refuse("frontier_add", "duplicate-need",
                 located: "\"#{need}\" on #{entry_ref(existing)}")
        end
        entry = conn[:frontier_entries].where(id: id).first
        position = question_tree.position(entry_id: id)
        "frontier entry opened: #{question_alias(position)}#{claim_cell(position)} — " \
          "#{reply_cell(position)} — uncertainty=#{entry[:uncertainty]} " \
          "relevance=#{entry[:relevance]} mass=#{entry[:uncertainty] * entry[:relevance]}"
      end

      private

      # THE REPLY'S POSITION (§S4.1): the descent names its stance and its
      # parent and says the chapter is INHERITED; a root names the chapter it
      # was filed beside, or the unfiled map.
      def reply_cell(position)
        roots = if position[:root_chapter_id].nil?
                  "unfiled map"
                else
                  "beside ch.#{position[:root_position]} \"#{position[:root_title]}\""
                end
        if position[:parent_seq]
          "#{position[:expansion_kind]} of Q#{position[:parent_seq]} " \
            "(depth #{position[:depth]}, #{roots} inherited)"
        else
          "root, #{roots}"
        end
      end

      # The stance `expansion=` names — required with a parent. The enum is
      # `QuestionTree::EXPANSIONS` (one copy); an unknown value is taught, not
      # left to the DDL's CHECK. Nothing here reads θ: the stance is legal at
      # every θ (note §2.5's ∀θ ruling).
      def resolve_stance!(args)
        value = args[:expansion].to_s
        unless Kquest::Queries::QuestionTree::EXPANSIONS.include?(value)
          refuse("frontier_add", "expansion-unknown",
                 got: args.key?(:expansion) ? value : "(no expansion named)",
                 takes: Kquest::Queries::QuestionTree::EXPANSIONS.join(" | "))
        end
        value
      end

      # The chapter `chapter_position=` names — nil when the parameter is
      # omitted; resolved in the `frontier_file` order (I01 DR-28): the
      # chapter is the structural referent, and when it is missing or
      # retired that is the first thing wrong. A second site of the
      # `frontier_file` resolution (the ONE-helper extraction is the third
      # site's — claim_add, the next entry — never a third copy).
      def resolve_chapter!(args)
        return nil unless args.key?(:chapter_position)

        position = Integer(args[:chapter_position].to_s, 10) rescue nil
        chapter = position && conn[:chapters].where(quest_id: quest_id, position: position).first
        unless chapter
          refuse("frontier_add", "unknown-chapter", chapter: args[:chapter_position].to_s)
        end

        if chapter.fetch(:state) != "active"
          refuse("frontier_add", "chapter-retired", position: chapter.fetch(:position),
                 title: chapter.fetch(:title), state: chapter.fetch(:state))
        end
        chapter
      end
    end
  end
end
