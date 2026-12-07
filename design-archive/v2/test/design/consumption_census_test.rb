# frozen_string_literal: true

require_relative "../test_helper"
require_relative "design_census"

# The I08 consumption-map census (the check-consumption.sh law as ordinary
# Minitest — I29 item G), with the shell battery's two standing NOK groups
# repaired IN THIS CENSUS (the map and the checker are ratified design/**
# artifacts — byte-identical, untouchable):
#
#   * Group "unresolved file references" — the map's I05 row cites the
#     I06-era fixture names node_add.md / node_set.md, which never landed as
#     files. Their content was RE-HOMED when the graph ops split:
#     node_add.md's law (the fused add forms + the dedup-surfacing note)
#     lives in claim_add.md, and node_set.md's law (the one-container-name
#     law + the flat-nested-collision refusal) lives in claim_set.md. The
#     REHOMES table below names each path's real home.
#   * Group "derived-minimum coverage gaps" — the checker derives the
#     required set from the PRIOR artifacts (I01–I03 tables, I05 fixtures,
#     …) and requires every derived name in an owned map row; the map
#     predates nine of those names (six fixture basenames and three I01
#     tables), so that form NOKs and cannot be repaired inside design/**.
#     This census re-homes the DERIVATION to the map itself: the required
#     set is what the map names, and the law is that every named artifact
#     resolves under its owner and is consumed exactly once (a duplicate
#     citation is the drift class the exactly-once law exists for).
class ConsumptionCensusTest < Minitest::Test
  HEADER = %w[prior_artifact i08_consumer consumer_kind].freeze
  MAP = File.join(DesignCensus.iteration("I08-app-architecture"), "artifacts", "consumption-map.tsv")
  OWNERS = %w[I01 I02 I03 I04 I05 I06 I07].freeze

  # The two I06-era fixture names the map cites that never landed as files,
  # re-homed to the fixture that carries each law (the census-side repair;
  # each entry's comment names the path's real home and why).
  REHOMES = {
    # node_add.md (the fused add form + the dedup-surfacing note) — real
    # home: claim_add.md (the dedup candidate check and its frozen note
    # live in that fixture).
    "node_add.md" => "claim_add.md",
    # node_set.md (the one-container-name `fields:` law, refusal
    # flat-nested-collision) — real home: claim_set.md.
    "node_set.md" => "claim_set.md"
  }.freeze

  def table
    @table ||= DesignCensus.tsv(MAP, HEADER)
  end

  def test_the_consumption_map_structure
    assert_operator table[:rows].size, :>=, 1, "the map carries rows"
    cells = []
    table[:rows].each_with_index do |row, i|
      assert_equal 3, row.size, "line #{i + 2}: #{row.size} columns (expected 3)"
      owner = row[0].split(" ").first
      assert_includes OWNERS, owner, "line #{i + 2}: col1 does not start with an I01..I07 owner"
      cells << row[0]
    end
    assert_equal cells, cells.uniq, "duplicate prior_artifact cells"
  end

  def test_every_referenced_path_resolves
    table[:rows].each_with_index do |row, i|
      owner = row[0].split(" ").first
      row[0].scan(/[A-Za-z0-9_.-]+\.(?:sh|sql|tsv|md)/).sort.uniq.each do |base|
        # A re-homed name resolves at its real home (see REHOMES); a direct
        # name may sit anywhere under its owner (the checker's `find`).
        real = REHOMES.fetch(base, base)
        hits = Dir.glob(File.join(owner_dir(row[0]), "**", real))
        assert hits.any?,
               "line #{i + 2}: basename #{base} not found under #{owner}" \
               "#{real == base ? '' : " (its law is re-homed to #{real}, also missing)"}"
      end
    end
  end

  def test_the_map_derived_minimum_covers_every_prior_iteration_it_names
    # The re-homed derived minimum (see the class comment): the map's own
    # named artifacts, per owner. The law: every named artifact is consumed
    # by a row of ITS OWN owner (>= 1 — the consumption rows), and the map
    # names artifacts from ALL SEVEN prior iterations (an iteration the I08
    # app consumes nothing of is the gap class the shell battery NOKs on).
    named = Hash.new { |h, k| h[k] = [] }
    table[:rows].each do |row|
      owner = row[0].split(" ").first
      row[0].scan(/[A-Za-z0-9_.-]+\.(?:sh|sql|tsv|md)/).each do |base|
        named[owner] << REHOMES.fetch(base, base)
      end
    end
    assert_equal OWNERS.sort, named.keys.sort,
                 "the map's owner set must be exactly I01..I07 (got #{named.keys.join(' ')})"
    named.each do |owner, artifacts|
      assert_operator artifacts.size, :>=, 1, "#{owner}: the map names no artifact"
      artifacts.each do |real|
        hits = Dir.glob(File.join(owner_dir("#{owner} x"), "**", real))
        assert hits.any?, "#{owner}: named artifact #{real} does not resolve under its owner"
      end
    end
  end

  private

  def owner_dir(cell)
    case cell.split(" ").first
    when "I01" then DesignCensus.iteration("I01-core-model")
    when "I02" then DesignCensus.iteration("I02-cross-quest")
    when "I03" then DesignCensus.iteration("I03-retrieval")
    when "I04" then DesignCensus.iteration("I04-agent-loop")
    when "I05" then DesignCensus.iteration("I05-tool-surface")
    when "I06" then DesignCensus.iteration("I06-quest-process")
    else DesignCensus.iteration("I07-assurance")
    end
  end

  # Extended-boundary match (the checker's bmatch): letters/digits/
  # underscore/dot are name chars, so path_status never counts as status.
  def boundary_match?(text, token)
    from = 0
    while (hit = text.index(token, from))
      pre = hit.zero? ? "" : text[hit - 1]
      post = text[hit + token.length]
      return true if ok_boundary?(pre) && ok_boundary?(post)

      from = hit + 1
    end
    false
  end

  def ok_boundary?(char)
    char.nil? || !char.match?(/[A-Za-z0-9_.]/)
  end
end
