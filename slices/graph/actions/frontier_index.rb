# frozen_string_literal: true

require_relative "../../../lib/kquest/queries/chapter_map"
require_relative "../../../lib/kquest/queries/claim_grade"
require_relative "../../../lib/kquest/queries/contracted_outline"
require_relative "../../../lib/kquest/ui/claim_grades"

module Graph
  module Actions
    # GET /quests/:quest_id/frontier — the FRONTIER INSPECTOR (I08 §4 row 3 /
    # I16 Part 5): the open/total + mass fuse reading (the law views), closure
    # classes, aging bands, the OVERHANG BADGE (CapRecords.overhang_by_surface
    # for this surface — I07 DR-05's wiring), server-side filter/sort by mass
    # decile / age / state, ALL CAPPED with "showing N of M". The hand-add
    # write is I17's (session-bearing, L13) — this surface is read-only.
    class FrontierIndex < Kquest::Action
      include Kquest::Deps["db.gateway"]

      def handle(req, res)
        user = current_user(req)
        require_login(req, res)

        quest_id = req.params[:quest_id]
        return halt_not_found(res) unless Kquest::Ui::Visibility.visible_quest?(
          conn, user_id: user.id, quest_id: quest_id
        )

        render_inertia(req, res, "Frontier/Index",
                       props: props(user, quest_id, req.params))
      end

      private

      def conn = gateway.connection

      def props(user, quest_id, params)
        listing = capped_entries(user, quest_id, params)
        map = Kquest::Queries::ChapterMap.new(conn: conn).map(quest_id: quest_id)
        # the grades (stage 2, I22 `report-view`): each chapter's grade
        # counts over its linked claims (the map's own rollup scope) —
        # read from the ONE grade reader; additive, the rollup line stays.
        grades = Kquest::Queries::ClaimGrade.new(conn: conn).by_chapter(quest_id: quest_id)
        # ONE read of the outline per request (I49's rule): the document, the
        # blind spot over it, and the staged TOTAL from the ONE count reader
        # (I56's law — the outline lists, `StagedProposals` counts; I59 §S1.6).
        outline = Kquest::Queries::ContractedOutline.new(conn: conn).call(quest_id: quest_id)
        {
          listing: listing,
          mass: mass_fuse(quest_id),
          closure_classes: closure_classes(quest_id),
          aging_bands: aging_bands(quest_id),
          overhang: overhang_badge(user),
          filters: filters(params),
          # the map (stage 1 step 3): the skeleton with its rollups + the
          # on-path / filed split — additive; the landed inspector props ride.
          chapters: map[:chapters].map { |ch| ch.merge(grades: grades.fetch(ch[:id], Kquest::Queries::ClaimGrade::EMPTY)) },
          split: map[:split],
          grade_labels: Kquest::Ui::ClaimGrades.labels,
          # The DOCUMENT (I49 `contracted-outline`; BRIEF §3, §6 L22): the
          # quest's contracted outline from the ONE reader — the same value
          # the other page hands its page. Nothing here derives an address, a
          # θ, a partition or a count.
          outline: outline,
          # THE BLIND SPOT (I59 `rivals` §S1.6) and the staged total (the ONE
          # count reader, I56) — the badge's number is the server's, never a
          # count the page takes.
          blind_spot: Kquest::Queries::BlindSpot.new(conn: conn)
                                               .call(quest_id: quest_id, outline: outline),
          staged_total: Kquest::Queries::StagedProposals.new(conn: conn).count(quest_id: quest_id),
          # THE SECTION STATES (I65 `ladder-assembly` §S2.9/D11): the SAME
          # payload's rows as {address => {state, escalated}} — the outline
          # rows render one badge each and derive nothing.
          section_states: Kquest::Queries::SectionCoverage.new(conn: conn)
                                                     .call(quest_id: quest_id, user_id: user.id)
                                                     .fetch(:chapters)
                                                     .flat_map { |ch| ch.fetch(:sections) }
                                                     .to_h { |r| [r.fetch(:address),
                                                                  {state: r.fetch(:state),
                                                                   escalated: r.fetch(:escalated)}] }
        }
      end

      # The entries (L15): principled order (the view's own mass-fuse order or
      # the caller's sort param), the config cap, telemetry — via the ONE
      # shared helper.
      def capped_entries(user, quest_id, params)
        dataset = entries_dataset(quest_id, params)
        # BOTH branches read the ONE tree view (I48 `question-tree`), so every
        # order column is qualified the same way and the tree fields travel
        # with every row.
        vq = Sequel[:v_question]
        open = params[:state]&.to_s != "closed"
        default_order = open ? :mass : :opened_at
        tie = vq[:question_seq]
        order = case params[:sort]&.to_s
                when "age" then [Sequel.desc(vq[:opened_at]), tie]
                when "uncertainty" then [Sequel.desc(vq[:uncertainty]), tie]
                when "relevance" then [Sequel.desc(vq[:relevance]), tie]
                else [Sequel.desc(vq[default_order]), tie]
                end
        Kquest::Ui::CappedListing.call(conn, dataset, surface: "frontier",
                                       user_id: user.id, quest_id: quest_id, order: order)
      end

      # Both listings read `v_question` (I48 `question-tree`) with the tree
      # fields the page renders — the alias, the subject claim (nullable), the
      # parent, the stance, the DEPTH and the branch's inherited chapter. The
      # props are the SERVER's: the page never walks the tree itself.
      TREE_FIELDS = %i[claim_id need uncertainty relevance mass opened_at
                       question_seq claim_seq parent_seq expansion_kind depth
                       root_chapter_id root_chapter_position root_chapter_title].freeze

      def entries_dataset(quest_id, params)
        state = params[:state]&.to_s == "closed" ? "closed" : "open"
        dataset = question_dataset(quest_id, state, params)
        dataset = apply_mass_decile(dataset, quest_id, params) if state == "open"
        apply_age_filter(dataset, params, open: state == "open")
      end

      # The listing rows over the ONE tree view. `where=` filters on the
      # EFFECTIVE filing — the branch's root chapter, so a DESCENT counts as
      # filed exactly when its root is: `filed` = the map (no root chapter),
      # `onpath` = beside a chapter (the map's landed vocabulary).
      def question_dataset(quest_id, state, params)
        vq = Sequel[:v_question]
        ds = conn[:v_question].where(vq[:quest_id] => quest_id, vq[:state] => state)
        ds = ds.select(Sequel[:id].as(:entry_id), *TREE_FIELDS.map { |f| vq[f] },
                       vq[:closed_at], vq[:closure_type], vq[:chapter_id], vq[:chapter_set_by],
                       vq[:chapter_reason])
        case params[:where]&.to_s
        when "filed" then ds.where(vq[:root_chapter_id] => nil)
        when "onpath" then ds.exclude(vq[:root_chapter_id] => nil)
        else ds
        end
      end

      # Mass decile (server-side): the d-th decile of the quest's mass range —
      # the rows whose mass sits in that band.
      def apply_mass_decile(dataset, quest_id, params)
        decile = Integer(params[:mass_decile].to_s, 10)
        return dataset unless decile.between?(1, 10)

        max_mass = conn[:v_question].where(quest_id: quest_id, state: "open").max(:mass) || 0
        floor = (max_mass * (decile - 1)) / 10.0
        dataset.where(Sequel[:v_question][:mass] >= floor)
      rescue ArgumentError, TypeError
        dataset
      end

      def apply_age_filter(dataset, params, open:)
        days = Integer(params[:age_days].to_s, 10)
        return dataset unless days.positive?

        col = Sequel[:v_question][:opened_at]
        dataset.where(Sequel.lit("? < now() - (? || ' days')::interval", col, days))
      rescue ArgumentError, TypeError
        dataset
      end

      def mass_fuse(quest_id)
        row = conn[:v_frontier_mass].where(quest_id: quest_id).first
        {open_entries: row ? row.fetch(:open_entries) : 0,
         mass: row ? row.fetch(:mass) : 0}
      end

      # The closure classes (the frontier's own vocabulary): how the set
      # closed — fetch / internal / refusal — plus still-open.
      def closure_classes(quest_id)
        conn[:frontier_entries].where(quest_id: quest_id).group(:state, :closure_type)
                               .select(:state, :closure_type,
                                       Sequel.lit("count(*) AS n")).to_a
      end

      # The aging bands (the aging_open_needs shape, I07 §6): the open set by
      # age band — day-one / under-a-week / over-the-7d-band / over-a-month.
      def aging_bands(quest_id)
        scope = conn[:frontier_entries].where(quest_id: quest_id, state: "open")
        {
          "under_1d" => scope.where(Sequel.lit("now() - opened_at < interval '1 day'")).count,
          "1d_to_7d" => scope.where(Sequel.lit("now() - opened_at >= interval '1 day' AND " \
                                                "now() - opened_at < interval '7 days'")).count,
          "7d_to_30d" => scope.where(Sequel.lit("now() - opened_at >= interval '7 days' AND " \
                                                "now() - opened_at < interval '30 days'")).count,
          "over_30d" => scope.where(Sequel.lit("now() - opened_at >= interval '30 days'")).count
        }
      end

      # The OVERHANG BADGE: this surface's overhang (I07 DR-05 — "lands with
      # the SSE dashboard"; the badge is its inspector-side half).
      def overhang_badge(user)
        Kquest::Ui::CapRecords.overhang_by_surface(conn, user_id: user.id)
                              .find { |r| r[:surface] == "frontier" }
      end

      def filters(params)
        {sort: params[:sort], state: params[:state], where: params[:where],
         mass_decile: params[:mass_decile], age_days: params[:age_days]}
      end
    end
  end
end
