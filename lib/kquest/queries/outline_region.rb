# frozen_string_literal: true

require "json"
require_relative "../engine/error"

module Kquest
  module Queries
    # THE FROZEN OUTLINE REGION (I55 `frozen-artifact`; plan ENTRY 4, Spec §S1/§S2;
    # note-20261207T0414Z §2.7). ONE renderer/pure parser, no connection, no clock,
    # no state.
    #
    # THE LAW THIS OBJECT SERVES: a bound report version's markdown carries the
    # outline it was written from, so a past version's outline can be read FROM ITS
    # OWN ARTIFACT and the tree can move without rewriting history (BRIEF §6 L22:
    # "recomputed at writing time, frozen per report version"). The reader that
    # computes it is `Kquest::Queries::ContractedOutline` and it does not move: this
    # file consumes its payload and never re-derives a section, an address, a θ or a
    # count.
    #
    # PLACE (§S1). The region is the FIRST bytes of the artifact (offset 0); the
    # writer's prose and the footnote block follow it unchanged. That is safe because
    # `report_draft#section_text` only ever APPENDS (`"\n## #{section}\n#{body}"`), so
    # a head-inserted region can never be overwritten by a later draft write, and
    # `report_bind` is the only composer of a bound body.
    #
    # BYTES (§S1). Exactly:
    #
    #     <!-- kq:outline:v1:begin -->
    #     <JSON.pretty_generate(payload)>
    #     <!-- kq:outline:v1:end -->
    #
    # and no trailing newline (the caller adds the one `\n` that separates the region
    # from the body). TWO facts make it a machine document that cannot collide with
    # the writer's grammar:
    #
    #   * no line of it starts with `## `, so no line of the region can forge a
    #     section heading line of the composed body that follows it (I61: a
    #     bound body's headings are the binder's own render — one line per
    #     rendered section): a reader scanning the bound artifact sees only
    #     the writer's headings.
    #   * the marker lines are the only non-JSON lines, each alone on its line, and
    #     the payload is `JSON.pretty_generate` of ONE hash in a FROZEN key order.
    #
    # FORGERY IS UNREPRESENTABLE, NOT FILTERED (§S1). A title containing
    # `<!-- kq:outline:v1:end -->`, a newline, `## a-heading`, `[^1]` or `kb:src:abc`
    # is a JSON STRING: JSON escapes the quote characters and no JSON value can put a
    # raw newline on a line of its own. So no field value can forge a marker (which
    # `extract` looks for by whole-line equality) and none can forge a heading. That
    # is why nothing here sanitises — there is nothing to sanitise.
    #
    # THE PARSE LAW (§S1). `extract` takes the FIRST begin marker and the FIRST end
    # marker after it; begin-without-end raises (`Kquest::Engine::Error` — a
    # truncated artifact is corruption, never an empty outline); a marker-shaped line
    # carrying any tag other than `v1` raises NAMING THE TAG (a newer artifact is
    # refused loudly, never misread). `parse` re-validates everything it reads, and an
    # UNKNOWN KEY AT ANY LEVEL RAISES: a field added in a later arc must bump the tag,
    # so a v1 reader can never silently drop a fact. That is the drift this entry
    # exists to prevent.
    class OutlineRegion
      FORMAT       = "kq:outline:v1"
      BEGIN_MARKER = "<!-- kq:outline:v1:begin -->"
      END_MARKER   = "<!-- kq:outline:v1:end -->"

      # A marker-SHAPED line, any version tag: the shape `extract` refuses when the
      # tag is not `v1` (and the shape a future arc will bump). Anchored, because a
      # marker is a whole line and never a substring.
      MARKER_LINE = /\A<!-- kq:outline:(v[0-9]+):(begin|end) -->\z/.freeze

      # The frozen key order (§S1's literal hash). `format` is first so a raw
      # artifact is readable as what it is; the six are exactly this and nothing else.
      KEYS = %i[format cap more totals map sections].freeze
      TOTALS_KEYS = %i[sections settled partial fresh owed with_content out_of_scope].freeze
      MAP_KEYS = %i[open].freeze
      SECTION_KEYS = %i[address level parent_address kind title chapter chain
                        section open closed theta warrant].freeze
      CHAPTER_KEYS = %i[position title state].freeze
      CHAIN_KEYS = %i[question_seq state depth expansion_kind].freeze
      THETA_KEYS = %i[value set_by reason set_on inherited].freeze
      WARRANT_KEYS = %i[claims terminal path_closed open].freeze

      CHAPTER_STATES = %w[active further_work retired].freeze
      SECTION_STATES = %w[settled partial fresh].freeze
      KINDS = %w[chapter question].freeze

      class << self
        # payload: {cap:, more:, totals:, map:, sections:} — `ContractedOutline#call`'s
        # keys. The hash is rebuilt in the frozen order; a payload that lacks a key
        # (or a section that lacks one) raises rather than writing a half-document.
        def render(payload)
          document = {
            "format" => FORMAT,
            "cap" => fetch_int(payload, :cap, "payload"),
            "more" => fetch_int(payload, :more, "payload"),
            "totals" => ordered(payload.fetch(:totals) { missing!(:totals, "payload") },
                                TOTALS_KEYS, "payload.totals").transform_values { |v| int!(v, "payload.totals") },
            "map" => ordered(payload.fetch(:map) { missing!(:map, "payload") },
                             MAP_KEYS, "payload.map").transform_values { |v| int!(v, "payload.map") },
            "sections" => sections(payload.fetch(:sections) { missing!(:sections, "payload") })
          }
          [BEGIN_MARKER, JSON.pretty_generate(document), END_MARKER].join("\n")
        end

        # String → the region body (String) or nil when the text carries no region
        # (a pre-entry artifact, §S6). Raises on truncation and on an unknown tag.
        def extract(text)
          lines = text.to_s.lines(chomp: true)
          # A marker-shaped line with another tag is refused FIRST and everywhere: a
          # newer artifact must never be misread as an artifact that carries no region.
          lines.each { |line| refuse_tag(line) }
          begin_at = lines.index(BEGIN_MARKER)
          return nil unless begin_at

          body = lines[(begin_at + 1)..] || []
          end_at = body.index(END_MARKER)
          if end_at.nil?
            raise Kquest::Engine::Error,
                  "the outline region at #{FORMAT} has no #{END_MARKER} line — the artifact " \
                  "is truncated; a truncated artifact is corruption, never an empty outline"
          end
          body[0...end_at].join("\n")
        end

        # String → {cap:, more:, totals:, map:, sections:} (symbol keys, ready to be
        # merged with `quest_id:` and `label:` by the caller) or nil when there is no
        # region. Every key is validated; an unknown one at any level raises.
        def parse(text)
          body = extract(text)
          return nil if body.nil?

          document = begin
            JSON.parse(body)
          rescue JSON::ParserError => e
            raise Kquest::Engine::Error,
                  "the outline region's body is not JSON (#{e.class}: #{e.message.lines.first&.strip}) " \
                  "— the artifact is corrupt; the bytes are the record"
          end
          validate!(document)
          # Symbol keys at EVERY level, so the payload is `ContractedOutline#call`'s own
          # shape and the caller merges `quest_id:`/`label:` into it without a second
          # transcription of the document.
          {cap: document["cap"], more: document["more"], totals: deep_sym(document["totals"]),
           map: deep_sym(document["map"]), sections: deep_sym(document["sections"])}
        end

        private

        def sections(rows)
          raise Kquest::Engine::Error, "payload.sections is not an Array — a half-document is never written" unless rows.is_a?(Array)

          rows.map do |section|
            ordered(section, SECTION_KEYS, "payload.section").then do |cell|
              {
                "address" => string!(cell["address"], "payload.section.address"),
                "level" => int!(cell["level"], "payload.section.level"),
                "parent_address" => nullable_string!(cell["parent_address"], "payload.section.parent_address"),
                "kind" => one_of!(cell["kind"], KINDS, "payload.section.kind"),
                "title" => string!(cell["title"], "payload.section.title"),
                "chapter" => chapter(cell["chapter"]),
                "chain" => chain(cell["chain"]),
                "section" => one_of!(cell["section"], SECTION_STATES, "payload.section.section"),
                "open" => int!(cell["open"], "payload.section.open"),
                "closed" => int!(cell["closed"], "payload.section.closed"),
                "theta" => theta(cell["theta"]),
                "warrant" => warrant(cell["warrant"])
              }
            end
          end
        end

        def chapter(cell)
          raise Kquest::Engine::Error, "payload.section.chapter is not a Hash" unless cell.is_a?(Hash)

          ordered(cell, CHAPTER_KEYS, "payload.section.chapter").then do |c|
            {"position" => int!(c["position"], "payload.section.chapter.position"),
             "title" => string!(c["title"], "payload.section.chapter.title"),
             "state" => one_of!(c["state"], CHAPTER_STATES, "payload.section.chapter.state")}
          end
        end

        # [] for a chapter section (the reader's own shape), never nil: a nil here
        # would be a second way to say "no run".
        def chain(steps)
          raise Kquest::Engine::Error, "payload.section.chain is not an Array" unless steps.is_a?(Array)

          steps.map do |step|
            raise Kquest::Engine::Error, "payload.section.chain[] is not a Hash" unless step.is_a?(Hash)

            ordered(step, CHAIN_KEYS, "payload.section.chain").then do |s|
              {"question_seq" => int!(s["question_seq"], "payload.section.chain.question_seq"),
               "state" => string!(s["state"], "payload.section.chain.state"),
               "depth" => int!(s["depth"], "payload.section.chain.depth"),
               "expansion_kind" => nullable_string!(s["expansion_kind"],
                                                    "payload.section.chain.expansion_kind")}
            end
          end
        end

        def theta(cell)
          raise Kquest::Engine::Error, "payload.section.theta is not a Hash" unless cell.is_a?(Hash)

          ordered(cell, THETA_KEYS, "payload.section.theta").then do |t|
            {"value" => string!(t["value"], "payload.section.theta.value"),
             "set_by" => string!(t["set_by"], "payload.section.theta.set_by"),
             "reason" => nullable_string!(t["reason"], "payload.section.theta.reason"),
             "set_on" => string!(t["set_on"], "payload.section.theta.set_on"),
             "inherited" => boolean!(t["inherited"], "payload.section.theta.inherited")}
          end
        end

        # A chapter carries its four counters; a question carries nil (§S5.3: a claim
        # attaches to a chapter, never to a question). nil is a value here, not an
        # absence of the key — that distinction is the validation's whole point.
        def warrant(cell)
          return nil if cell.nil?
          raise Kquest::Engine::Error, "payload.section.warrant is not a Hash or nil" unless cell.is_a?(Hash)

          ordered(cell, WARRANT_KEYS, "payload.section.warrant").then do |w|
            WARRANT_KEYS.to_h { |key| [key.to_s, int!(w[key.to_s], "payload.section.warrant.#{key}")] }
          end
        end

        # ── the validation of what a reader is handed ──────────────────────

        def validate!(document)
          raise Kquest::Engine::Error, "the outline region's body is not a JSON object" unless document.is_a?(Hash)

          exact_keys!(document, KEYS, "the region")
          unless document["format"] == FORMAT
            raise Kquest::Engine::Error,
                  "the outline region declares format #{document["format"].inspect}, not #{FORMAT.inspect} " \
                  "— a v1 reader refuses a document it did not write"
          end

          int!(document["cap"], "cap")
          int!(document["more"], "more")
          exact_keys!(document["totals"], TOTALS_KEYS, "totals")
          document["totals"].each { |key, value| int!(value, "totals.#{key}") }
          exact_keys!(document["map"], MAP_KEYS, "map")
          document["map"].each { |key, value| int!(value, "map.#{key}") }
          raise Kquest::Engine::Error, "sections is not an Array" unless document["sections"].is_a?(Array)

          document["sections"].each_with_index { |section, i| validate_section!(section, i) }
        end

        def validate_section!(section, index)
          where = "sections[#{index}]"
          raise Kquest::Engine::Error, "#{where} is not an object" unless section.is_a?(Hash)

          exact_keys!(section, SECTION_KEYS, where)
          string!(section["address"], "#{where}.address")
          int!(section["level"], "#{where}.level")
          nullable_string!(section["parent_address"], "#{where}.parent_address")
          one_of!(section["kind"], KINDS, "#{where}.kind")
          string!(section["title"], "#{where}.title")
          validate_chapter!(section["chapter"], "#{where}.chapter")
          raise Kquest::Engine::Error, "#{where}.chain is not an Array" unless section["chain"].is_a?(Array)

          section["chain"].each_with_index { |step, j| validate_chain!(step, "#{where}.chain[#{j}]") }
          one_of!(section["section"], SECTION_STATES, "#{where}.section")
          int!(section["open"], "#{where}.open")
          int!(section["closed"], "#{where}.closed")
          validate_theta!(section["theta"], "#{where}.theta")
          validate_warrant!(section["warrant"], "#{where}.warrant")
        end

        def validate_chapter!(cell, where)
          raise Kquest::Engine::Error, "#{where} is not an object" unless cell.is_a?(Hash)

          exact_keys!(cell, CHAPTER_KEYS, where)
          int!(cell["position"], "#{where}.position")
          string!(cell["title"], "#{where}.title")
          one_of!(cell["state"], CHAPTER_STATES, "#{where}.state")
        end

        def validate_chain!(step, where)
          raise Kquest::Engine::Error, "#{where} is not an object" unless step.is_a?(Hash)

          exact_keys!(step, CHAIN_KEYS, where)
          int!(step["question_seq"], "#{where}.question_seq")
          string!(step["state"], "#{where}.state")
          int!(step["depth"], "#{where}.depth")
          nullable_string!(step["expansion_kind"], "#{where}.expansion_kind")
        end

        def validate_theta!(cell, where)
          raise Kquest::Engine::Error, "#{where} is not an object" unless cell.is_a?(Hash)

          exact_keys!(cell, THETA_KEYS, where)
          string!(cell["value"], "#{where}.value")
          string!(cell["set_by"], "#{where}.set_by")
          nullable_string!(cell["reason"], "#{where}.reason")
          string!(cell["set_on"], "#{where}.set_on")
          boolean!(cell["inherited"], "#{where}.inherited")
        end

        def validate_warrant!(cell, where)
          return if cell.nil?

          raise Kquest::Engine::Error, "#{where} is not an object or nil" unless cell.is_a?(Hash)

          exact_keys!(cell, WARRANT_KEYS, where)
          WARRANT_KEYS.each { |key| int!(cell[key.to_s], "#{where}.#{key}") }
        end

        # A marker-SHAPED line with another tag is a document this reader cannot
        # read: refuse it, naming the tag (§S1).
        def refuse_tag(line)
          match = MARKER_LINE.match(line)
          return unless match
          return if match[1] == "v1"

          raise Kquest::Engine::Error,
                "the artifact carries an outline region tagged #{match[1]} — this reader speaks " \
                "#{FORMAT} only; a newer region is refused loudly rather than misread"
        end

        # ── the small laws ────────────────────────────────────────────────

        def ordered(hash, keys, where)
          raise Kquest::Engine::Error, "#{where} is not an object" unless hash.is_a?(Hash)

          exact_keys!(hash, keys, where)
          keys.to_h { |key| [key.to_s, hash.fetch(key) { hash.fetch(key.to_s) }] }
        end

        def exact_keys!(hash, keys, where)
          raise Kquest::Engine::Error, "#{where} is not a JSON object" unless hash.is_a?(Hash)

          actual = hash.keys.map(&:to_s)
          expected = keys.map(&:to_s)
          unknown = actual - expected
          unless unknown.empty?
            raise Kquest::Engine::Error,
                  "#{where} carries key(s) #{unknown.sort.inspect} that #{FORMAT} does not define " \
                  "(#{expected.join(', ')}) — a field added in a later arc must bump the tag, so a v1 " \
                  "reader refuses rather than silently drops a fact"
          end
          missing = expected - actual
          return if missing.empty?

          raise Kquest::Engine::Error,
                "#{where} is missing key(s) #{missing.inspect} — a half-document is never written " \
                "and is never read as one"
        end

        def fetch_int(payload, key, where)
          int!(payload.fetch(key) { missing!(key, where) }, "#{where}.#{key}")
        end

        def missing!(key, where)
          raise Kquest::Engine::Error,
                "#{where} has no #{key.inspect} — the region is rendered from the reader's own " \
                "payload (cap, more, totals, map, sections) and a missing key is a half-document"
        end

        def deep_sym(value)
          case value
          when Hash then value.to_h { |key, inner| [key.to_sym, deep_sym(inner)] }
          when Array then value.map { |inner| deep_sym(inner) }
          else value
          end
        end

        def int!(value, where)
          return value if value.is_a?(Integer)

          raise Kquest::Engine::Error, "#{where} is #{value.inspect}, not an Integer"
        end

        def string!(value, where)
          return value if value.is_a?(String)

          raise Kquest::Engine::Error, "#{where} is #{value.inspect}, not a String"
        end

        def nullable_string!(value, where)
          return nil if value.nil?

          string!(value, where)
        end

        def boolean!(value, where)
          return value if [true, false].include?(value)

          raise Kquest::Engine::Error, "#{where} is #{value.inspect}, not a boolean"
        end

        def one_of!(value, allowed, where)
          return value if allowed.include?(value)

          raise Kquest::Engine::Error, "#{where} is #{value.inspect}, not one of #{allowed.inspect}"
        end
      end
    end
  end
end
