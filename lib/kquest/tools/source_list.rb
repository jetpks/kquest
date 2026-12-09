# frozen_string_literal: true

module Kquest
  module Tools
    # The staged-corpus listing (I05 §2): C-id, title, role (citable/agenda),
    # snapshot bytes, chunk/embed state — staging order, capped with a
    # teaching continuation (L15). The C-id IS the staging ordinal (the same
    # (added_at, source_id) index the binding pass reserves — one law).
    class SourceList < Base
      tool_name "source_list"

      parameters { {"type" => "object", "properties" => {"after" => {"type" => "string"}}} }

      def execute(**args)
        cap = cfg("tools.cap_source_list_rows")
        index = Kquest::Queries.source_index(conn, user_id: user_id, quest_id: quest_id)
        start = args[:after] ? issued_staging_ordinal(args[:after], index.size) : 0
        rows = index[start, cap + 1] || []

        chunk_state = chunk_state(rows)
        # D8 (I60): the declared independence cell — a source's declaration
        # (independence_set_by marks it; the columns DEFAULT to 'unknown', so
        # the default is never a declaration) renders what it derives from or
        # shares a sphere with, by the referenced source's C-id.
        c_ids = {}
        rows.each_with_index { |row, i| c_ids[row.fetch(:id)] = "C#{i + 1}" }
        lines = rows.first(cap).map.with_index(start) do |row, i|
          chunks = chunk_state[row.fetch(:id)]
          "C#{i + 1} [#{row.fetch(:urn)}] #{row.fetch(:role)} \"#{row.fetch(:title)}\" " \
            "#{row.fetch(:snapshot_byte_count)} bytes chunks=#{chunks[:chunks]} " \
            "#{chunks[:embedded] ? 'embedded' : 'not-embedded'}#{independence_cell(row, c_ids)}"
        end
        if rows.size > cap
          lines << cap_note(n: cap, last_id: "C#{start + cap}")
        end
        lines.empty? ? "no sources staged" : lines.join("\n")
      end

      private

      # The declared cell (D8): ` independence=<kind>→<C-id>` when the
      # declaration references another staged source; ` independence=<kind>`
      # for a declaration with no reference (independent). Undeclared rows
      # render no cell (the landed line byte-identical).
      def independence_cell(row, c_ids)
        return "" if row[:independence_set_by].nil? || row[:independence_set_by] == "unknown"

        kind = row[:independence_kind]
        of_id = row[:independence_of]
        return " independence=#{kind}" if of_id.nil?

        c_id = c_ids.fetch(of_id, nil)
        c_id ? " independence=#{kind}→#{c_id}" : " independence=#{kind}"
      end

      # The staging cursor's ISSUED-RANGE law (BACKLOG H3): a well-formed
      # C-cursor past the corpus index refuses with the SAME invalid-cursor
      # line — never the `no sources staged` empty answer, never a silent
      # re-page from the start.
      def issued_staging_ordinal(after, size)
        ordinal = cursor_ordinal(after, prefix: "C")
        refuse_cursor(after, prefix: "C") if ordinal > size
        ordinal
      end

      # The chunk/embed state per source: the chunk rows for the day-one
      # strategy + whether vectors exist for them (the embed leg's state).
      def chunk_state(rows)
        return {} if rows.empty?

        ids = rows.map { |r| r.fetch(:id) }
        counts = Hash.new(0)
        conn[:chunks].where(source_id: ids).each { |c| counts[c.fetch(:source_id)] += 1 }
        embedded = Hash.new(false)
        unless counts.empty?
          strategy_ids = conn[:chunks].where(source_id: ids).select(:strategy_id).distinct.map { |r| r[:strategy_id] }
          chunk_ids = conn[:chunks].where(source_id: ids).select(:id).map { |r| r[:id] }
          unless chunk_ids.empty?
            tables = conn[:embedding_models].where(status: "active").select(:table_name).map { |r| r[:table_name] }
            tables.each do |table|
              next unless table =~ /\Aemb_[a-z0-9_]+\z/

              embedded[true] = true if conn[table.to_sym].where(chunk_id: chunk_ids).count.positive?
            end
            _ = strategy_ids
          end
        end
        rows.to_h do |r|
          n = counts[r.fetch(:id)]
          [r.fetch(:id), {chunks: n, embedded: n.positive? && embedded[true]}]
        end
      end
    end
  end
end
