# frozen_string_literal: true

require "digest"
require "securerandom"
require "fast/uuid"
require_relative "engine/error"
require_relative "pipeline/base58"

module Kquest
  # THE `kq:` IDENTITY GRAMMAR (I52 `report-identity`; plan-20261127-v3-arc-2
  # ENTRY 3; note-20261207T0414Z §2.9, ruled with the operator in full).
  #
  # §2.9's grammar, and this module is its one implementation:
  #
  #     string  := "kq:" field (":" field)*
  #     field   := segment | ""            (an elided ancestor is an EMPTY field)
  #     segment := type "-" b58
  #
  # The colon is a FIELD SEPARATOR and nothing else — no slash, no `//`, no
  # glue. The STORED value is always the component (`report-<b58>`, a column's
  # own value); the `kq:` form is RENDERED at the API/UI boundary from the
  # parent chain. A handle is never a second column mirroring a row (BRIEF
  # §6 L17: anything derivable is rebuildable), and the composed URI is never
  # stored.
  #
  # ONE ALPHABET. `Kquest::Pipeline::Base58` is the codebase's only base58
  # encoder; `TYPES` declares only per-type LENGTHS. This module never
  # re-spells the alphabet — the same reason §G4 D1 refused a plpgsql mint: a
  # second implementation of an alphabet is the drift class this space's
  # conventions forbid.
  #
  # A HANDLE IS A NAME, NEVER A CAPABILITY (§2.9's trust boundary). Nothing
  # here decides visibility: `report_version_for` returns the row with its
  # `quest_id` and the caller keeps deciding by `user_id`/membership, exactly
  # as `Kquest::Ui::Visibility` already does.
  #
  # MINTED, NOT FABRICATED (§AC5.3). A handle is a base58 rendering of entropy
  # — never a substring, prefix, hex tail or other truncation of a uuid. The
  # deterministic arm (`seed_handle`) hashes the seed through SHA-256 first, so
  # a pre-existing row's handle is derived and reproducible without being
  # readable as the value it replaced.
  module Identity
    # §2.9's per-type table, declared WHOLE so no later entry invents a length.
    # Only `quest` and `report` carry columns and CHECKs in this iteration; the
    # other three names are the grammar's, not this entry's DDL.
    TYPES = {"quest" => 10, "report" => 10, "baseline" => 10, "src" => 10, "chunk" => 12}.freeze

    # The mint's retry budget (§S1.5): a name collision is re-minted, and a
    # source that always collides is BOUNDED — never an infinite loop.
    ATTEMPTS = 8

    # The scheme and the separator. One string each: the grammar has exactly
    # one scheme, and the colon is a field separator only.
    SCHEME = "kq"
    SEPARATOR = ":"

    # The bitcoin base58 alphabet as a CHARACTER CLASS — the CHECKs'
    # `[1-9A-HJ-NP-Za-km-z]` is this same set (no 0, O, I, l). Spelled here as
    # a class, NOT as an alphabet: the alphabet itself lives once, in
    # `Kquest::Pipeline::Base58`.
    B58_CLASS = "[1-9A-HJ-NP-Za-km-z]"

    # A component: `type-b58`. The base58 body's LENGTH is the type table's
    # business (checked below), so the grammar here is the shape only.
    SEGMENT = /\A([a-z]+)-(#{B58_CLASS}+)\z/

    # The unique indexes a MINTED NAME can collide with — and nothing else is a
    # name collision (§AC2). MEASURED on PostgreSQL 18.7, because the obvious
    # reading of the list is wrong in a way that would silently disable the
    # retry: an EXACT duplicate of `report_versions.id` reports
    # `report_versions_pkey` (a primary key IS the exact-uniqueness index on the
    # column), while only a CASE-DIFFERING twin reaches
    # `uq_report_versions_id_lower`. `quests.handle` carries no exact unique
    # index, so both of its collisions report `uq_quests_handle_lower`. Every
    # other index — `uq_report_versions_quest_seq` above all — is not a name and
    # re-raises immediately: the loop is never a blanket retry.
    #
    # The same pair for the promise (I55 `frozen-artifact` §S11 F-55.1): a baseline
    # is a minted name too (`TYPES` already declares `baseline => 10`), so its exact
    # collision must re-mint on `report_baselines_pkey` and its case-differing twin
    # on `uq_report_baselines_id_lower` — otherwise §2.9's "a collision is a retry,
    # not corruption" would be false for the one handle this arc adds.
    NAME_INDEXES = %w[report_versions_pkey uq_report_versions_id_lower uq_quests_handle_lower
                      report_baselines_pkey uq_report_baselines_id_lower].freeze

    def self.type_table
      TYPES.map { |name, length| "#{name}=#{length}" }.join(", ")
    end

    # ── the mint ──────────────────────────────────────────────────────────

    # The ONE mint path: `type-` + the first `TYPES[type]` characters of the
    # base58 rendering of `entropy`. Pure — no DB, no clock, no state.
    def self.handle(type, entropy:)
      name = type.to_s
      length = TYPES.fetch(name) do
        raise Kquest::Engine::Error,
              "identity: #{type.inspect} is not a handle type — the grammar declares five " \
              "(#{type_table}); only `quest`, `report` and `baseline` have columns in this build"
      end
      body = Kquest::Pipeline::Base58.encode(entropy)[0, length]
      "#{name}-#{body}"
    end

    # The runtime arm: fresh CSPRNG entropy through the same encoder and the
    # same truncation as `seed_handle` — one mint path, two entropies.
    def self.mint(type)
      handle(type, entropy: SecureRandom.bytes(32))
    end

    # The deterministic arm — the migration's and the test vector's. The seed
    # is a SHA-256 digest of a namespaced string, so the handle cannot be read
    # off the value it was derived from (the uuid it replaced).
    def self.seed_handle(type, seed)
      handle(type, entropy: Digest::SHA256.digest("kquest/identity/#{type}/#{seed}"))
    end

    # ── the grammar ───────────────────────────────────────────────────────

    # Compose the rendered form. It NEVER stores anything: the components are
    # already on their rows and the URI is derived at the boundary. A nil
    # component renders as an EMPTY FIELD (§2.9's elided ancestor), which is
    # why `uri(nil, "report-Y")` reads `kq::report-Y`.
    def self.uri(*handles)
      [SCHEME, *handles.map { |h| h.to_s }].join(SEPARATOR)
    end

    # Read the grammar — no more. One entry per field: `{handle:, type:, body:}`
    # for a present component, `{handle: nil}` for an elided one. Anything the
    # grammar does not admit raises and names the shape; nothing is guessed,
    # normalised or repaired.
    def self.parse(string)
      text = string.to_s
      fields = text.start_with?("#{SCHEME}#{SEPARATOR}") ? text.split(SEPARATOR, -1).drop(1) : [text]
      if fields.empty? || fields.last.empty?
        raise Kquest::Engine::Error, malformed(text, "it ends with an empty field — there is no component to name")
      end

      fields.map { |field| field.empty? ? {handle: nil} : segment(text, field) }
    end

    # The one handle→row lookup, and the elided alias's whole implementation
    # (§G4 D11). It reads the LAST field — a report handle is globally unique,
    # so `kq::report-<b58>` is an alias for `kq:quest-…:report-<b58>` — and it
    # compares through `lower()` so a pasted, lowercased handle still resolves
    # (§AC2.2: APFS + Shrine `FileSystem` are case-insensitive, so the mint is
    # the value's case and the LOOKUP is the tolerant side).
    #
    # `nil` is "no such version" (the door's 404 class). Only malformed text
    # raises. No visibility decision is made here: the handle is a name.
    def self.report_version_for(conn, string)
      last = parse(string).last
      unless last.fetch(:type) == "report"
        others = TYPES.keys - ["report"]
        raise Kquest::Engine::Error,
              "identity: #{string.to_s.inspect} names a #{last.fetch(:type)} handle — the elided alias " \
              "resolves a REPORT version only (the four other types this build knows are " \
              "#{others.join(', ')}; the report handle is the only one that names a report version)"
      end

      conn[:report_versions]
        .where(Sequel.lit("lower(id) = lower(?)", last.fetch(:handle)))
        .first
    end

    # ── the mints a caller needs a name for ───────────────────────────────

    # The ONE app-side v7 (§G4 D5). `Fast::UUID.uuid` returns the canonical v7
    # STRING — the true drop-in for the stdlib v4 mint this build retired from
    # production code, which also returned a String (§AC7's grep is a tripwire
    # over `lib app slices config script`, so even the NAME of the retired call
    # does not appear in production source — this comment included).
    # `Fast::UUID.generate` is NOT this: it returns a `Fast::UUID` value object,
    # and six of the seven sites it replaced put that String into a `uuid`
    # parameter, a blob path or a Redis identity. A second spelling of the v7
    # mint in production code is a finding, not a style choice.
    def self.uuid_v7
      Fast::UUID.uuid
    end

    # The mint's retry loop (§S1.5). Mint, hand the handle to the caller's
    # insert, and on a name collision mint again — up to `attempts`, then
    # re-raise. The block's return value is this method's return value, so the
    # caller reads back whatever it needs (a report version reads its own row
    # back by the handle; a quest door keeps the uuid PK its insert returned).
    #
    # The SAVEPOINT is not decoration: PostgreSQL aborts a whole transaction on
    # a unique violation, so without it a retry inside the harness's audit
    # transaction would fail with "current transaction is aborted" and the
    # retry would never reach the minters. Released on success, rolled back on
    # a collision — the failed insert leaves nothing behind.
    def self.with_minted_handle(conn, relation:, type:, attempts: ATTEMPTS)
      tries = 0
      begin
        tries += 1
        conn.transaction(savepoint: true) { yield mint(type) }
      rescue Sequel::UniqueConstraintViolation => error
        raise unless name_collision?(error) && tries < attempts

        retry
      end
    end

    # Was this unique violation the CASE law — i.e. does its message name one of
    # `NAME_INDEXES`? `uq_report_versions_quest_seq` and friends say no, and
    # those must never be retried.
    def self.name_collision?(error)
      NAME_INDEXES.any? { |name| error.message.include?(name) }
    end

    # One present field → its parsed entry, or a raise naming the shape.
    def self.segment(text, field)
      match = SEGMENT.match(field)
      raise Kquest::Engine::Error, malformed(text, "#{field.inspect} is not `type-b58`") unless match

      name, body = match[1], match[2]
      length = TYPES[name]
      raise Kquest::Engine::Error, malformed(text, "#{name.inspect} is not a handle type (#{type_table})") unless length
      unless body.length == length
        raise Kquest::Engine::Error,
              malformed(text, "a #{name} handle carries #{length} base58 characters, #{field.inspect} carries #{body.length}")
      end

      {handle: field, type: name, body: body}
    end
    private_class_method :segment

    def self.malformed(text, why)
      "identity: cannot parse #{text.inspect} — #{why}. The grammar is " \
      "`kq:` field (\":\" field)*, field := `type-b58` or empty (an elided ancestor), " \
      "and the type table is #{type_table}."
    end
    private_class_method :malformed
  end
end
