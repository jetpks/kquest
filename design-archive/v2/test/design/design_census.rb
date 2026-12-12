# frozen_string_literal: true

# The design-census helper (I29 `suite-isolation`, item G) — NOT a test file
# (no `*_test.rb` suffix, so no suite run ever loads it alone). The eight
# census files under test/design/ parse the RATIFIED design artifacts through
# this module instead of re-implementing the checkers' parsers; the 21 shell
# checkers stay on disk byte-identical (design/** is untouched by this lane).
#
# `KQUEST_DESIGN_ROOT` overrides the design root so a mutation probe can point
# a census at a mutated COPY of design/ and prove the census non-vacuous.
module DesignCensus
  REPO_ROOT = File.expand_path("../..", __dir__)

  # The DDL artifacts the `schema-law (<name>)` evidence form greps (the
  # check-fixtures.sh SQLFILES list, root-relative under the design root).
  SCHEMA_LAW_FILES = [
    "I01-core-model/artifacts/schema.sql", "I01-core-model/artifacts/canonical-queries.sql",
    "I02-cross-quest/artifacts/schema-i02.sql", "I02-cross-quest/artifacts/queries-i02.sql",
    "I03-retrieval/artifacts/schema-i03.sql", "I03-retrieval/artifacts/queries-i03.sql"
  ].freeze

  class << self
    def root
      ENV["KQUEST_DESIGN_ROOT"] || File.join(REPO_ROOT, "design")
    end

    def iteration(name)
      File.join(root, name)
    end

    # The space root: the machine's outer checkout (holds repos/fast-llm and
    # the PoC notes the space-relative citations point at). Walks up from the
    # real repo root (Dir.pwd) at most four levels for a directory containing
    # repos/ → nil when absent (the honest skip's only trigger).
    def space_root
      dir = Dir.pwd
      5.times do
        return dir if File.directory?(File.join(dir, "repos"))

        parent = File.dirname(dir)
        return nil if parent == dir

        dir = parent
      end
      nil
    end

    # The DESIGN.md traceability table's R-### rows: [{id:, status:, row:}].
    def traceability_rows(dir)
      File.readlines(File.join(dir, "DESIGN.md"), chomp: true)
          .grep(/\A\|\s*R-\d{3}\s*\|/)
          .map do |line|
            cells = line.split("|").map(&:strip)
            {id: cells[1], status: cells[2], row: line}
          end
    end

    # DECISIONS.md's DR-NN records: [{id:, header:, body:}] (body = the lines
    # under the `## DR-NN …` header, joined).
    def decisions(dir)
      records = []
      File.readlines(File.join(dir, "DECISIONS.md"), chomp: true).each do |line|
        if line.start_with?("## DR-")
          records << {id: line.split[1], header: line, body: []}
        elsif records.any?
          records.last[:body] << line
        end
      end
      records.map { |r| r[:body] = r[:body].join("\n"); r }
    end

    # A DECISIONS.md record's named field carries non-empty text: the marker
    # line matches `**<field>` with any parenthetical suffix (the ratified
    # convention of the later checkers — e.g. `**Decision (amended to the
    # ruled shape):**`); the text after `**<field>…**` on the same line, else
    # a next line that is not a new `**Field`.
    def field_present?(body, field)
      lines = body.split("\n")
      marker = lines.index { |l| l.include?("**#{field}") }
      return false unless marker

      rest = lines[marker].sub(/\A.*\*\*#{Regexp.escape(field)}[^*]*\*\*/, "")
      return true if rest.strip != ""

      nxt = lines[marker + 1]
      !(nxt.nil? || nxt.start_with?("**"))
    end

    # The mermaid erDiagram blocks' entities and relationship-named entities
    # (the check-coverage.sh awk, erDiagram-filtered).
    def erd_tokens(dir)
      entities = []
      relations = []
      in_fence = false
      in_erd = false
      File.readlines(File.join(dir, "DESIGN.md"), chomp: true).each do |line|
        if line.start_with?("```")
          in_fence = !in_fence
          in_erd = false
          next
        end
        next unless in_fence
        if line.include?("erDiagram")
          in_erd = true
          next
        end
        next unless in_erd
        words = line.split
        entities << words[0] if words[1] == "{"
        if line.include?("--")
          head = line.split(":").first.to_s
          head.split.each { |w| relations << w if w.match?(/\A[a-z_][a-z_0-9]*\z/) }
        end
      end
      {entities: entities.sort.uniq, relations: relations.sort.uniq}
    end

    # The `CREATE TABLE <name> (` names in a DDL text.
    def create_tables(sql_text)
      sql_text.scan(/^\s*CREATE TABLE ([a-z_][a-z_0-9]*) \(/).flatten.sort.uniq
    end

    # A TSV parsed against its exact header (a mismatch raises): rows are
    # field arrays, header excluded.
    def tsv(path, columns)
      lines = File.readlines(path, chomp: true)
      header = lines.first.split("\t")
      raise "header mismatch in #{path}: #{header.inspect} (want #{columns.inspect})" unless header == columns

      {header: header, rows: lines[1..].map { |l| l.split("\t", -1) }}
    end

    # A fixture file parsed against the STRICT I05 format (the
    # check-fixtures.sh awk): one `## <tool>` header, one `### canonical`
    # section (a non-empty fenced block), every `### refusal: <class_id>`
    # with exactly one REFUSAL: line (inside a fence, non-empty text) and
    # exactly one EVIDENCE: line, plus the `### answer` segment count.
    def fixture(path)
      result = {tool: nil, header_count: 0, canonical_ok: false, refusals: [], answers: 0}
      sec = :top
      in_fence = false
      refusal = nil
      File.readlines(path, chomp: true).each do |line|
        in_fence = !in_fence if line.start_with?("```")
        if line.start_with?("## ")
          result[:header_count] += 1
          result[:tool] = [result[:tool], line.sub(/\A##\s+/, "")].compact.join(" ").strip
          sec = :hdr
          next
        end
        if line.start_with?("### canonical")
          flush_refusal(result, refusal)
          refusal = nil
          sec = :canonical
          next
        end
        if line.start_with?("### refusal:")
          flush_refusal(result, refusal)
          sec = :refusal
          refusal = {id: line.split("refusal: ", 2)[1].to_s.rstrip, refusal_count: 0,
                     refusal_in_fence: false, refusal_text: false, evidence_count: 0, evidence: nil}
          next
        end
        if line.start_with?("### ")
          flush_refusal(result, refusal)
          refusal = nil
          sec = :other
          if line.start_with?("### answer")
            result[:answers] += 1
          end
          next
        end
        case sec
        when :refusal
          if line.start_with?("REFUSAL:")
            refusal[:refusal_count] += 1
            refusal[:refusal_in_fence] = true if in_fence
            refusal[:refusal_text] = true if line.sub(/\AREFUSAL:\s*/, "").length.positive?
          end
          if line.start_with?("EVIDENCE:")
            refusal[:evidence_count] += 1
            refusal[:evidence] = line.sub(/\AEVIDENCE:\s*/, "")
          end
        when :canonical
          result[:canonical_ok] = true if in_fence && !line.strip.empty?
        end
      end
      flush_refusal(result, refusal)
      result
    end

    # Resolve one evidence-style citation cell: strip the " §…" anchor
    # suffix, then absolute / repo-root-relative / space-root-relative. The
    # `schema-law (<name>)` form resolves every `+`-separated name in the
    # I01–I03 DDL artifacts (the check-fixtures.sh law). Returns
    # [ok, detail].
    def resolve_evidence(cell)
      cell = cell.strip
      if cell.start_with?("schema-law (")
        names = cell[/\Aschema-law\s*\((.*)\)\s*\z/, 1].to_s
        return [false, "schema-law with empty name"] if names.empty?

        missing = names.split("+").map(&:strip).reject(&:empty?).reject do |name|
          SCHEMA_LAW_FILES.any? do |rel|
            File.exist?(File.join(root, rel)) && File.read(File.join(root, rel)).include?(name)
          end
        end
        missing.empty? ? [true, nil] : [false, "schema-law objects absent: #{missing.join(', ')}"]
      else
        path = cell.split(" §", 2).first.to_s
        return [false, "empty path"] if path.empty?

        return [true, path] if File.exist?(path)
        return [true, File.join(REPO_ROOT, path)] if File.exist?(File.join(REPO_ROOT, path))
        sr = space_root
        return [true, File.join(sr, path)] if sr && File.exist?(File.join(sr, path))

        [false, "does not resolve: #{path}"]
      end
    end

    private

    def flush_refusal(result, refusal)
      result[:refusals] << refusal if refusal
    end
  end
end
