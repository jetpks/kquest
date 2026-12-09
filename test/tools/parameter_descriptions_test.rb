# frozen_string_literal: true

require_relative "../support/tool_rig"
require "fast/completions"

# I60 first-try-tools — AC1/AC11: every parameter the model meets on the
# touched tools carries a description stating the law the finding named
# (the caps, the id formats, the pair rules, the closure-type decision
# procedure, the terminal object with its three types, the kind rule), and
# the description reaches the wire (the harness wrapper forwards the
# schema; strict mode keeps `description` — inside the first anyOf arm for
# an optional property, §G7's measured shape).
class ParameterDescriptionsTest < Minitest::Test
  include ToolRig

  # AC1's touched set: every parameter of the nine tools, plus
  # source_read's `chunk` (the finding's §4 lever — 0 descriptions across
  # every callable tool at the base, P18).
  TOUCHED = {
    "frontier_close" => %w[claim question closure_type closure_note],
    "edge_add" => %w[from type to kind],
    "evidence_add" => %w[src byte_start byte_end reading independence independence_of relation
                         supports_new supports],
    "claim_add" => %w[text terminal basis chapter_position],
    "web_fetch" => %w[url result save],
    "web_search" => %w[query max_results],
    "report_draft" => %w[version section deliverable working],
    "claim_set" => %w[node fields text terminal],
    "node_get" => %w[node],
    "source_read" => %w[chunk]
  }.freeze

  def described?(schema)
    schema.is_a?(Hash) && schema["description"].is_a?(String) && !schema["description"].empty?
  end

  def tool_properties(name)
    build_tool(name).parameters.fetch("properties")
  end

  def test_every_parameter_of_the_touched_tools_carries_a_description
    TOUCHED.each do |tool, expected|
      props = tool_properties(tool)
      missing = expected.reject { |param| described?(props[param]) }
      assert_empty missing,
                   "#{tool}: every named parameter carries a non-empty description (missing: #{missing.join(', ')})"
      # source_read's AC names only `chunk`; the other nine tools describe
      # every property
      if tool != "source_read"
        unexpected = props.keys - expected
        assert_empty unexpected.reject { |param| described?(props[param]) },
                     "#{tool}: an undescribed property ships (#{unexpected.join(', ')})"
      end
    end
    assert_includes TOUCHED["source_read"], "chunk", "source_read's `chunk` is named (AC1)"
  end

  def test_descriptions_reach_the_wire_verbatim_and_through_strict_mode
    TOUCHED.each_key do |tool|
      raw = build_tool(tool).parameters
      strict = Fast::Completions::ConstrainedSampling.make_strict_json_schema(raw)
      props = strict.fetch("properties")
      raw.fetch("properties").each do |param, schema|
        description = schema["description"]
        next unless description

        emitted = props.fetch(param)
        survived = described?(emitted) ||
                   (emitted["anyOf"].is_a?(Array) && emitted["anyOf"].first.is_a?(Hash) &&
                    emitted["anyOf"].first["description"] == description)
        assert survived,
               "#{tool}.#{param}: the description survives the gem's strict-mode emission " \
               "(optional properties move INSIDE the first anyOf arm — §G7's measured shape)"
        assert_equal description, survived && (described?(emitted) ? emitted["description"] : emitted["anyOf"].first["description"]),
                     "#{tool}.#{param}: the description reaches the wire VERBATIM"
      end
    end
  end

  def test_the_descriptions_state_the_laws_the_finding_named
    descriptions = TOUCHED.flat_map { |tool, params|
      params.map { |param| [tool, param, tool_properties(tool).dig(param, "description").to_s] }
    }
    spot = {
      "2048" => "claim_add.text ≤ 2048 bytes",
      "primary-empirical" => "the terminal object's three types",
      "undetermined" => "the closure-type decision procedure",
      "never" => "the independence_of pair rule",
      "once" => "declare independence once",
      "synthesis" => "the edge_add kind rule",
      "SR" => "the result alias id format",
      "VERBATIM" => "copy ids verbatim",
      "20,000" => "the report body cap",
      "null" => "clearing a terminal via null",
      "E" => "the E-ordinal id format"
    }
    spot.each do |needle, law|
      hit = descriptions.find { |_, _, text| text.downcase.include?(needle.downcase) }
      assert hit, "no description states #{law} (the needle `#{needle}` is nowhere)"
    end
    # the pair rules in two lines (the finding §3.4/§4)
    assert_includes tool_properties("evidence_add")["independence_of"]["description"],
                    "NEVER the cited source itself"
    assert_includes tool_properties("frontier_close")["claim"]["description"],
                    "exactly ONE of claim and question, never both"
  end
end

Minitest.after_run { puts "PARAMETER_DESCRIPTIONS_OK" }
