# frozen_string_literal: true

module Kquest
  module Tools
    # The ONE source of every frozen refusal text and canonical call (I14
    # Part 2): the frozen fixture files under
    # lib/kquest/tools/fixtures/ are PARSED AT RUNTIME — no
    # refusal text, canonical call, or canonical answer shape is copied into
    # any tool, query object, or test (copies drift; the fixtures are the
    # byte source of record). `check-fixtures.sh` parses the same strict
    # format; this loader parses it in Ruby.
    #
    #   Texts.tool_names                  → the 26 frozen fixture names (order = I05's tools block)
    #   Texts.canonical_calls(tool)       → every `### canonical` fenced JSON block (T-CALL)
    #   Texts.answer_block(tool)          → the canonical section's ```text block (the frozen answer shape)
    #   Texts.refusal(tool, class, **slots) → the frozen REFUSAL: line, slot-substituted
    #   Texts.error_class(tool, class)    → the census-able rule-id token (DR-01)
    #   Texts.answer_segment(tool, segment_id) → the frozen `### answer:` template
    #   Texts.answer(tool, segment_id, **slots) → the answer template, slot-substituted
    #
    # The template law (frozen text, located values — T-LOCATE/DR-01): the
    # frozen REFUSAL: lines are TEMPLATES. A token is a Ruby named reference
    # (`%{key}`) whose value is THE CALL'S OWN located data, passed by the
    # caller as a keyword whose key is the token name; `Texts.refusal` is
    # the plain format render `frozen_refusal(tool, class_id) % slots`. A
    # missing or typo'd slot raises the native loud `KeyError` from
    # `String#%` (a wiring defect, never a silent fallback), and extra keys
    # are ignored. No literal `%` exists outside well-formed `%{[a-z_0-9]+}`
    # tokens in any frozen line — a loader test enforces this (a stray `%`
    # would break the format render).
    #
    # `harness.md`'s texts keep their landed I13/I15 producers (the
    # ToolHarness constants); the loader reads that file too so the census
    # (26 tools / 65 refusal sections + 1 answer segment) parses 1:1 with
    # check-fixtures.sh.
    module Texts
      FIXTURES_DIR = File.expand_path("fixtures", __dir__)

      module_function

      # The ordered 32-name inventory (I05 §2's `tools` block, the census
      # order; the domain split opened the list with the three write names;
      # I05 DR-16 added `frontier_list` and I05 DR-17 `chapter_build` beside
      # their families). I50 `proposal-unit` removed `topic_questions` (it
      # never had a fixture — its canonical call was in-code) and added the
      # three proposal verbs beside the report pair: `propose` (the agent's
      # staging verb), `dispose` and `edit` (the operator's). I64
      # `section-review` added `section_review` beside the report pair (the
      # arc's one tool — the accept ladder's verifier verb).
      TOOL_NAMES = %w[
        claim_add evidence_add claim_set node_get edge_add frontier_add frontier_close
        frontier_file frontier_list
        chapter_build
        status search list paths mass neighbors
        source_read source_grep source_list
        web_search web_fetch
        retrieve
        report_draft report_bind section_review
        propose dispose edit
        harness quest_status subagent_spawn subagent_status
      ].freeze

      # ── the fixture parse (one pass per file, memoized) ─────────────────

      def fixture_path(tool)
        File.join(FIXTURES_DIR, "#{tool}.md")
      end

      def parsed(tool)
        @parsed ||= {}
        @parsed[tool] ||= parse_fixture(tool)
      end

      def parse_fixture(tool)
        path = fixture_path(tool)
        # An unknown TOOL is a wiring defect, loud and typed (the
        # frozen_refusal KeyError precedent — I15 G4(5) pins it: an
        # agenda_stage lookup raises KeyError, never a silent nil, never a
        # bare Errno::ENOENT).
        raise KeyError, "no fixture file for #{tool.inspect} (fixtures/#{tool}.md)" unless File.file?(path)

        text = File.read(path)
        canonicals = []
        answer = nil
        refusals = {}
        answers = {}

        canonical = text.split(/^### canonical\n/).fetch(1, nil)
        if canonical
          canonical = canonical.split(/^### /).first
          canonical.scan(/^```(\w*)\n(.*?)^```$/m) do |lang, body|
            if lang == "text"
              answer = body.strip
            else
              canonicals << body.strip
            end
          end
        end

        text.scan(/^### refusal: ([^\n]+)\n(.*?)(?=^### |^## |\z)/m) do |class_id, section|
          # the FULL frozen line (the REFUSAL: prefix is the fixture's byte)
          line = section[/^REFUSAL: .*/]
          raise "fixture #{tool}.md class #{class_id}: no REFUSAL: line" unless line

          refusals[class_id.strip] = line
        end

        # The NEW frozen section kind (I15 E1/E2 — the RULED-IN zero-match
        # answer): exactly ONE ```text block per section (the template) —
        # a section without one is a wiring defect, raised loudly.
        text.scan(/^### answer: ([^\n]+)\n(.*?)(?=^### |^## |\z)/m) do |segment_id, section|
          # the FIRST ```text block body (the fence is exactly ```text)
          body = section[/^```text\n(.*?)^```$/m, 1]
          raise "fixture #{tool}.md answer #{segment_id}: no ```text block" unless body

          answers[segment_id.strip] = body.strip
        end

        {canonicals: canonicals, answer: answer, refusals: refusals, answers: answers}
      end

      def tool_names = TOOL_NAMES

      def canonical_calls(tool) = parsed(tool).fetch(:canonicals)

      def answer_block(tool) = parsed(tool).fetch(:answer)

      def refusal_classes(tool) = parsed(tool).fetch(:refusals).keys

      # The tool's registered description (T-CALL): opens with EVERY canonical
      # call the fixture carries (each write tool's one canonical call opens
      # its description).
      def canonical_description(tool)
        parsed(tool).fetch(:canonicals).join("\n")
      end

      # The census-able rule-id token (DR-01): the first UPPER-CASE run of the
      # frozen line after the REFUSAL: prefix (e.g. "DUPLICATE-LABEL"). This
      # is the `tool_calls.error_class` value (the ENTRY 7 census surface).
      # Three classes carry the rule-id INSIDE their first slot's composed
      # value (the caller's own "UNKNOWN-LABEL: …"-shaped locate — claim_set
      # unknown-field, list unknown-label, subagent_spawn profile-unknown),
      # so their tokenized template's prefix position IS the slot token; the
      # rule-id there is the class_id's own upcase form (verified identical
      # to the prefix reading for every other class).
      def error_class(tool, class_id)
        line = frozen_refusal(tool, class_id)
        line[/\AREFUSAL: ([A-Z][A-Z0-9-]*)/, 1] ||
          (class_id.upcase if line.start_with?("REFUSAL: %{"))
      end

      # The frozen REFUSAL: line rendered as a template: the fixture line's
      # %{key} tokens take their values from the caller's slots. Raises
      # loudly on an unknown tool/class (a wiring defect) and on a missing
      # slot (the native KeyError from String#% — T-LOCATE: the locate is
      # concrete, never elided).
      def refusal(tool, class_id, **slots)
        frozen_refusal(tool, class_id) % slots
      end

      def frozen_refusal(tool, class_id)
        parsed(tool).fetch(:refusals).fetch(class_id) do
          raise KeyError, "no frozen refusal class #{class_id.inspect} in fixtures/#{tool}.md"
        end
      end

      # ── the `### answer:` segments (I15 E2 — the RULED-IN zero-match
      #    answer; the same one-frozen-rendering law as the refusals) ────

      # The frozen ANSWER template (an unknown tool/segment raises KeyError
      # loudly — the frozen_refusal precedent; no second copy exists).
      def answer_segment(tool, segment_id)
        parsed(tool).fetch(:answers).fetch(segment_id) do
          raise KeyError, "no frozen answer segment #{segment_id.inspect} in fixtures/#{tool}.md"
        end
      end

      # The plain format render (the template law: `frozen_segment % slots`
      # — the native KeyError on a missing slot, extra keys ignored).
      def answer(tool, segment_id, **slots)
        answer_segment(tool, segment_id) % slots
      end

      # ── the §3.9 SUCCESS-NOTE texts (pinned constants — NOT fixture
      #    sections; byte-pinned by texts_test.rb against DESIGN.md §3.9
      #    parsed at runtime; the landed I13 pattern) ──────────────────────

      # bare note (a claim created satisfying nothing):
      BARE_NOTE = "(satisfies nothing — add terminal, derives_from, or frontier_add before the phase gate)"

      # unreferenced note (a claim created with no evidence):
      UNREFERENCED_NOTE = "(unreferenced — claims need ≥1 evidence node before the phase gate)"

      # coercion note (a coerced success; <what> = e.g. "terminal:string→object"):
      COERCION_NOTE = "(coerced %<what>s — the tool-call layer stringified a complex value; " \
                      "nest it under fields: to avoid)"

      # dedup-candidates note (near hits; candidates pre-rendered by the tool
      # as "K<m> (near_dup, cosine <c>)" segments joined with ", "):
      DEDUP_NOTE_TAIL = "attach evidence to the existing claim or reword if genuinely distinct; " \
                        "nothing is " \
                        "auto-merged"
      DEDUP_CANDIDATES_NOTE = "dedup candidates: [%<candidates>s] — #{DEDUP_NOTE_TAIL}"

      # budget echo (every web result):
      BUDGET_ECHO_NOTE = "web_calls=%<used>s/%<cap>s"

      # cap-continuation note (every capped listing):
      CAP_NOTE = "(capped at %<n>s rows — resume with after:\"%<last_id>s\"; " \
                 "ordering is principled, never shuffled)"
      # overlap note (ENTRY 2, the dedup-note precedent — a SUCCESS note on
      # an overlapping-but-distinct citation; exact duplicate ranges are
      # refused): <overlap> renders as "E<ordinal>, bytes <s>–<e>" — the
      # lowest-E-ordinal intersecting row.
      OVERLAP_NOTE = "(overlaps %<overlap>s — a different reading of an overlapping range is " \
                     "independently citable; exact duplicate ranges are refused)"

      module_function

      def bare_note = BARE_NOTE
      def unreferenced_note = UNREFERENCED_NOTE
      def coercion_note(what) = format(COERCION_NOTE, what: what)
      def dedup_candidates_note(candidates) = format(DEDUP_CANDIDATES_NOTE, candidates: candidates)
      def budget_echo_note(used:, cap:) = format(BUDGET_ECHO_NOTE, used: used, cap: cap)
      def cap_note(n:, last_id:) = format(CAP_NOTE, n: n, last_id: last_id)
      def overlap_note(overlap) = format(OVERLAP_NOTE, overlap: overlap)
    end
  end
end
