# frozen_string_literal: true

module Reports
  module Actions
    # POST /quests/:quest_id/report/draft — the operator's SECTION DRAFT (I17
    # Part 5 / I61 `section-drafts`: same tools, same constraints, same
    # audit): through OperatorWrite.write!(tool_name: "report_draft", …) with
    # params version (optional) + section + deliverable + working (the old
    # `body` accepted as the deliverable — the tool's own coercion) — the
    # tool's own section law (one reader, UNPLACED staging, bound versions
    # frozen — a section's next revision is written by its address) and
    # refusals apply verbatim; audited both sides. Opens/reuses the operator
    # session on demand. OWNER-gated.
    class ReportDraft < Kquest::Action
      include Kquest::Deps["db.gateway"]

      def handle(req, res)
        user = current_user(req)
        require_login(req, res)

        quest_id = req.params[:quest_id]
        quest = Kquest::Ui::OperatorWrite.owner_quest!(conn, user_id: user.id, quest_id: quest_id)
        return halt_not_found(res) unless quest

        section = req.params[:section].to_s.strip
        deliverable = req.params[:deliverable].to_s
        # The old shape's name accepted (the tool's own body → deliverable coercion).
        deliverable = req.params[:body].to_s if deliverable.empty? && !req.params[:body].to_s.empty?
        working = req.params[:working].to_s
        if section.empty? || (deliverable.empty? && working.empty?)
          halt_unprocessable(res, ["a section address and at least one region (deliverable or " \
                                   "working) are required"])
        end

        # THE LAUNCH GATE'S WORDS, ANSWERED (I59 §S1.8; R3): `open_session!`
        # RAISES the WriteGuard when a live holder of another session is
        # visible — the house rescue (briefing_session.rb's four lines)
        # renders it 422 verbatim instead of the raw 500.
        session = begin
          Kquest::Ui::OperatorWrite.open_session!(
            conn, user: {id: user.id, username: user.username}, quest: quest,
            purpose: "operator_write"
          )
        rescue Kquest::Engine::Error => e
          res.flash["alert"] = e.message
          halt_unprocessable(res, [e.message])
        end

        args = {section: section}
        args[:deliverable] = deliverable unless deliverable.to_s.empty?
        args[:working] = working unless working.empty?
        version = req.params[:version].to_s.strip
        unless version.empty?
          # An EXPLICIT target names an EXISTING version on the quest's chain
          # (the landed tool's version-frozen refusal still applies verbatim
          # for a BOUND one; an unknown target teaches HERE — never a 500).
          seq = begin
            Integer(version, 10)
          rescue ArgumentError, TypeError
            halt_unprocessable(res, ["version names a version_seq on the quest's chain — got #{version.inspect}"])
          end
          target = conn[:report_versions].where(quest_id: quest_id, version_seq: seq).first
          halt_unprocessable(res, ["no version #{seq} on this quest's chain — the version " \
                                   "view's chain is the listing"]) unless target
          args[:version] = version
        end

        outcome = Kquest::Ui::OperatorWrite.write!(conn, session: session,
                                                   tool_name: "report_draft", args: args)
        unless outcome.fetch(:ok)
          res.flash["alert"] = outcome.fetch(:outcome)
          halt_unprocessable(res, [outcome.fetch(:outcome)])
        end
        redirect_back_with_flash(req, res, fallback: "/quests/#{quest_id}/report",
                                 notice: outcome.fetch(:outcome))
      end

      private

      def conn = gateway.connection
    end
  end
end
