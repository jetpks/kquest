# frozen_string_literal: true

module Quest
  module Actions
    # GET /quests/:quest_id/briefing — the CHAT page (I18 the §8 amendment;
    # was the I17 staging-forms briefing): the quest row + state; the agenda
    # list (the quest's role-`agenda` sources via quest_sources ⋈ sources —
    # capped, surface `briefing`, the UNCHANGED query); the open briefing
    # session state; the binding decompose round-1 phase id; the current
    # topic_questions + the topic; the TRANSCRIPT (the ledger blob replayed through
    # the reader's sink seam — BriefingTranscript.for_session, tail-capped
    # with the honest omitted count) + the QUEUED (still-`enqueued` operator
    # turns of the open session — the worker's service order); and the
    # `agenda_staged` gate state (the transition law's own predicate shape:
    # ≥1 agenda source — rendered HONESTLY: sign-off without staged agenda
    # leaves the worker `awaiting_briefing`, presented, never blocked).
    #
    # I51 `briefing-pen` makes the page the pen's surface, ADDITIVELY (Spec
    # §S5.2, D9): `skeleton:` is the ONE outline payload the Report tab and the
    # frontier panel already mount (one `call` per request, passed to both
    # props), and `terminus:` is the briefing's derived state from its ONE
    # reader (`Queries::BriefingState` — the same read the Finalize door
    # refuses on). The `session` prop gains `purpose:` so the page can say WHICH
    # contract is live. Every landed prop stays BYTE-IDENTICAL, `topic_questions`
    # included: the page in THIS tree still reads it (surface retires its use).
    # OWNER-gated (Part 0.1). The agenda/gate/questions render AS TRANSCRIPT
    # CONTEXT — never as forms.
    class BriefingIndex < Kquest::Action
      include Kquest::Deps["db.gateway"]

      def handle(req, res)
        user = current_user(req)
        require_login(req, res)

        quest_id = req.params[:quest_id]
        quest = Kquest::Ui::OperatorWrite.owner_quest!(conn, user_id: user.id, quest_id: quest_id)
        return halt_not_found(res) unless quest

        render_inertia(req, res, "Quests/Briefing", props: props(quest, user.id))
      end

      private

      def conn = gateway.connection

      def props(quest, user_id)
        qid = quest.fetch(:id)
        session = Kquest::Ui::OperatorWrite.current_session(conn, quest_id: qid)
        agenda = capped_agenda(qid, user_id)
        # The 2026-11-27 continuity fix (the shakedown's "the whole
        # conversation disappeared"): reading no longer gates on a LIVE
        # session. A pause banks the operator session (pause-delivery), and
        # the page used to blank — while every byte stayed durable. The
        # binding phase now resolves from the quest's LATEST operator
        # session (live or banked), and the questions ride the newest
        # phase result that carries them — the conversation is the QUEST's,
        # sessions are transport.
        binding_phase = binding_phase_for(qid)
        questions = questions_for(qid)
        # ONE read of the outline per request: the skeleton prop and the
        # terminus' `staged`/`accepted` counts ride the SAME payload (D8).
        skeleton = Kquest::Queries::ContractedOutline.new(conn: conn).call(quest_id: qid)
        {
          quest: quest_props(quest),
          session: session && {id: session.fetch(:id), model: session.fetch(:model),
                               phase_id: session.fetch(:phase_id),
                               purpose: session.fetch(:purpose),
                               started_at: session.fetch(:started_at).iso8601},
          agenda: agenda,
          agenda_staged: agenda[:rows].any?,
          topic_questions: questions || [],
          topic: quest.fetch(:topic),
          transcript: transcript(qid),
          queued: queued(session),
          unsent: unsent(qid),
          binding_phase_id: binding_phase && binding_phase.fetch(:id),
          binding_phase: binding_phase && "#{binding_phase.fetch(:kind)}" \
                                          "(#{binding_phase.fetch(:round_no)}/" \
                                          "#{binding_phase.fetch(:attempt_no)})",
          skeleton: skeleton,
          # THE BLIND SPOT (I59 `rivals` §S1.6; AC4's same-payload arm): the
          # ONE metric over the ONE outline payload this page already
          # computed — the reader derives from it, it never re-reads the
          # document. The briefing and the Frontier page answer the SAME
          # value for the same quest.
          blind_spot: Kquest::Queries::BlindSpot.new(conn: conn)
                                               .call(quest_id: qid, outline: skeleton),
          terminus: Kquest::Queries::BriefingState.new(conn: conn)
                                                   .terminus(quest_id: qid, outline: skeleton),
          stream_url: "/quests/#{qid}/stream",
          console_url: "/quests/#{qid}/console",
          view_url: "/quests/#{qid}"
        }
      end

      def quest_props(quest)
        {id: quest.fetch(:id), topic: quest.fetch(:topic), state: quest.fetch(:state)}
      end

      # The replayed conversation (the cold-boot law + the continuity fix):
      # EVERY operator session's ledger blob, oldest→newest, through the
      # reader's sink seam — pauses and rollovers fragment sessions, never
      # the conversation. Per-session tail-caps keep the honest omitted
      # count (summed).
      def transcript(quest_id)
        sessions = conn[:sessions].where(quest_id: quest_id, driver: "operator")
                                 .order(:started_at).to_a
        lines = []
        omitted = 0
        sessions.each do |s|
          page = Kquest::Ui::BriefingTranscript.for_session(conn, s)
          lines.concat(page.fetch(:lines))
          omitted += page.fetch(:omitted)
        end
        {lines: lines, omitted: omitted}
      end

      # The binding phase (session-independent): the LATEST operator
      # session's phase — the conversation's home phase, banked or live.
      def binding_phase_for(quest_id)
        session = conn[:sessions].where(quest_id: quest_id, driver: "operator")
                                 .order(Sequel.desc(:started_at)).first
        session && conn[:phases].where(id: session.fetch(:phase_id)).first
      end

      # REPOINTED AND INCLUDING `proposed` (§S2 row 22; G5): the page's prop is
      # the chapters' own text — `intent || title`, in `position` order — with
      # a staged row listed, because the briefing page is where the operator
      # reads what the agent staged before disposing of it. Same prop name,
      # same `Array<String>` shape: `app/frontend/**` is untouched.
      #
      # The `phases.result["topic_questions"]` carrier is NOT read any more —
      # the fixture plants one to prove it.
      def questions_for(quest_id)
        conn[:chapters].where(quest_id: quest_id).order(:position)
            .select_map([:intent, :title])
            .map { |intent, title| intent || title }
      end

      # The open session's still-`enqueued` turns in service order (the
      # worker's own ORDER BY seq) — rendered as queued. No session →
      # nothing is servable (PH0-CU-2; a banked session's leftovers are the
      # dead-letter mark's business, never "queued").
      def queued(session)
        return [] unless session

        conn[:briefing_turns]
          .where(session_id: session.fetch(:id), state: "enqueued")
          .order(:seq)
          .select(:id, :seq, :body, :created_at)
          .to_a
      end

      # The CLOSED operator sessions' still-`enqueued` turns (the banked
      # residue, I20 Part 7): a governor bank (bank_session!) closes the
      # session WITHOUT the dead-letter door, so these rows are reached by NO
      # door until the next sign-off (end_session!'s dead-letter UPDATE is
      # quest-keyed and catches them then). Rendered mutation-free as unsent —
      # never queued (PH0-CU-2: only an open session's rows are servable); no
      # new door, no worker change, no cap.
      def unsent(quest_id)
        conn[:briefing_turns]
          .join(:sessions, Sequel[:sessions][:id] => Sequel[:briefing_turns][:session_id])
          .where(Sequel[:sessions][:quest_id] => quest_id,
                 Sequel[:sessions][:driver] => "operator")
          .exclude(Sequel[:sessions][:ended_at] => nil)
          .where(Sequel[:briefing_turns][:state] => "enqueued")
          .order(Sequel[:briefing_turns][:seq])
          .select(Sequel[:briefing_turns][:id], Sequel[:briefing_turns][:seq],
                  Sequel[:briefing_turns][:body], Sequel[:briefing_turns][:created_at])
          .to_a
      end

      # The agenda staging list: role-`agenda` sources joined on the quest —
      # capped (L15, surface `briefing`), most recently added first.
      def capped_agenda(quest_id, user_id)
        dataset = conn[:quest_sources]
                  .join(:sources, Sequel[:sources][:id] => Sequel[:quest_sources][:source_id])
                  .where(Sequel[:quest_sources][:quest_id] => quest_id,
                         Sequel[:sources][:role] => "agenda")
                  .select(Sequel[:sources][:id], Sequel[:sources][:urn],
                          Sequel[:sources][:title], Sequel[:quest_sources][:added_at])
        Kquest::Ui::CappedListing.call(
          conn, dataset,
          surface: "briefing", user_id: user_id, quest_id: quest_id,
          order: [Sequel.desc(Sequel[:quest_sources][:added_at]), Sequel.desc(Sequel[:sources][:id])]
        )
      end

    end
  end
end
