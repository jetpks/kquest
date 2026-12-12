# frozen_string_literal: true

module Kquest
  module Queries
    # THE HONESTY FRAME'S RENDERER (I65 `ladder-assembly` §S2.5; supervisor
    # rulings R4/R8). Machine-written MARKDOWN from the ONE coverage payload
    # (`Queries::SectionCoverage`) — the same law as I55's outline region:
    # composed by the binder BEFORE the scans and NEVER scanned. It renders;
    # it derives nothing (every number and every θ is the payload's).
    #
    # THE WORDS ARE FROZEN (§S1): a test byte-compares a rendered frame
    # against its fixture. A title interpolates with its whitespace runs
    # collapsed to single spaces (the landed heading law, I61 D15) — a
    # hostile title forges no line of this frame.
    class HonestyFrame
      BEGIN_MARKER = "<!-- kq:frame:v1:begin -->".freeze
      END_MARKER = "<!-- kq:frame:v1:end -->".freeze

      # θ per chapter (root question), with provenance (R4).
      def self.theta_line(chapter)
        own = "#{chapter.fetch(:theta)}, set by #{chapter.fetch(:set_by)}"
        own += chapter[:reason].to_s.strip.empty? ? "" : ": #{one(chapter[:reason])}"
        own += " (inherited from the quest)" if chapter[:inherited]
        own
      end

      def self.render(coverage:, topic:, quest_theta:, quest_stop:)
        c = coverage
        lines = []
        lines << BEGIN_MARKER
        lines << "## What this report is"
        lines << ""
        lines << "A warranted claim graph about **#{one(topic)}**, read through its contracted " \
                 "outline. This front matter is machine-written from the quest's own state at " \
                 "the bind — it is never the model's prose."
        lines << ""
        per = c[:chapters].map do |ch|
          esc = ch[:escalated].empty? ? "" : " (#{ch[:escalated].size} escalated: #{ch[:escalated].join(', ')})"
          "\"#{one(ch[:title])}\" #{ch[:accepted]} of #{ch[:promised]}#{esc}"
        end
        lines << "**Accepted coverage:** #{c[:accepted]} of #{c[:promised]} promised sections " \
                 "accepted (#{c[:percent]} %) — promised = the baseline's question sections" \
                 "#{c[:denominator] == 'live' ? ' (no baseline yet: the live outline stands as the promise)' : ''}" \
                 "#{"; per chapter: #{per.join(' · ')}" unless per.empty?}" \
                 "#{"; #{c[:chapter_drafts][:accepted]} accepted chapter draft(s), counted separately" if c[:chapter_drafts][:accepted].positive?}" \
                 "#{"; #{c[:retired]} promised section(s) retired from the outline" if c[:retired].positive?}" \
                 "#{"; #{c[:appeared].size} accepted section(s) outside the promise: #{c[:appeared].join(', ')}" unless c[:appeared].empty?}."
        lines << ""
        lines << "**θ (the shape of attention) per chapter (root question), with provenance:** " \
                 "#{c[:chapters].map { |ch| "\"#{one(ch[:title])}\" — #{theta_line(ch)}" }.join(' · ')}; " \
                 "the quest: #{quest_theta}, stop #{quest_stop}."
        lines << ""
        lines << "**The map:** #{c[:map][:open]} open question(s) stand beside no chapter (BRIEF §3) — " \
                 "they are the map, never a section; the machine-written outline region below lists the tree."
        if c[:open_questions].empty?
          lines << ""
          lines << "**Open questions inside the outline:** none."
        else
          lines << ""
          lines << "**Open questions inside the outline (#{c[:open_questions].size}#{c[:open_questions_more].positive? ? " of #{c[:open_questions].size + c[:open_questions_more]}" : ''} sections):**"
          c[:open_questions].each do |o|
            lines << "- #{o[:address]} \"#{one(o[:title])}\" — #{o[:open]} open (#{o[:questions].join(', ')})"
          end
          lines << "(+#{c[:open_questions_more]} more)" if c[:open_questions_more].positive?
        end
        lines << ""
        if c[:unplaced].positive?
          keys = c[:unplaced_keys].map { |k| "\"#{one(k)}\"" }
          lines << "**Unplaced drafts:** #{c[:unplaced]} (keys: #{keys.join(', ')}#{c[:unplaced_more].positive? ? "; +#{c[:unplaced_more]} more" : ''}) — drafted prose that names no section; never bound."
        else
          lines << "**Unplaced drafts:** none."
        end
        lines << END_MARKER
        "#{lines.join("\n")}\n"
      end

      # ONE line (I61 D15): a title's whitespace runs — newlines included —
      # collapse to single spaces.
      def self.one(text)
        text.to_s.gsub(/\s+/, " ").strip
      end
    end
  end
end
