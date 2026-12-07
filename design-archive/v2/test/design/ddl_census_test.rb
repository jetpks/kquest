# frozen_string_literal: true

require_relative "../test_helper"
require_relative "design_census"

# The design-DDL census (the three check-ddl.sh laws as ordinary Minitest —
# I29 item G). Provisioning (ruled deviation, I29 driver 2026-12-05 —
# notes/escalation-20261205T1245Z-i29-isolation-the-wall.md): the design
# chain is BUILT ONCE per class on this class's template scratch (each
# chain case whose PROOF is the build still drives the ladder itself), and
# the per-stage seed-contract minimums run on `createdb -T` CLONES of the
# template at their own stage — a clone is provisionally identical to the
# built state (the build is the same verbatim psql application the shell
# scripts run; only the copy is new). The template is THIS class's own
# scratch (`kquest_design_census_<pid>_test`, dropped at process exit,
# CREATE EXTENSION vector FIRST); nothing else prepares it.
#
#   * test_the_i01_chain_applies_schema_then_seed — still BUILDS ladder
#     stages 1-2 (schema.sql then seed.sql) and asserts the I01 seed landed.
#   * test_the_i02_delta_applies_additively_after_i01 — still BUILDS stages
#     3-4 additively on top of whatever the ladder has.
#   * test_the_i03_delta_applies_additively_after_i01_and_i02 — still BUILDS
#     stages 5-6.
#   * test_the_seed_contract_minimums_are_the_scripts_own — the scripts'
#     own `('name', (SELECT …))` assert tuples (parsed from check-ddl.sh at
#     run time, never a frozen count), each stage's set asserted on a CLONE
#     of the template frozen at that stage — the same per-stage state the
#     shell scripts assert, without rebuilding it three times.
class DdlCensusTest < Minitest::Test
  TEMPLATE = "kquest_design_census_#{Process.pid}_test".freeze
  I01 = DesignCensus.iteration("I01-core-model").freeze
  I02 = DesignCensus.iteration("I02-cross-quest").freeze
  I03 = DesignCensus.iteration("I03-retrieval").freeze

  # The additive chain (the scripts' apply order), a memoized stage ladder on
  # the template: ensure_chain applies missing steps in order, so the cases
  # pass in ANY Minitest method order.
  CHAIN = [
    [1, File.join(I01, "artifacts", "schema.sql")],
    [2, File.join(I01, "artifacts", "seed.sql")],
    [3, File.join(I02, "artifacts", "schema-i02.sql")],
    [4, File.join(I02, "artifacts", "seed-i02.sql")],
    [5, File.join(I03, "artifacts", "schema-i03.sql")],
    [6, File.join(I03, "artifacts", "seed-i03.sql")]
  ].freeze

  class << self
    def applied_stage = @applied_stage || 0

    attr_writer :applied_stage
  end

  def test_the_i01_chain_applies_schema_then_seed
    ensure_chain(2)
    assert_operator scalar("SELECT count(*) FROM users").to_i, :>=, 1, "the I01 seed landed"
  end

  def test_the_i02_delta_applies_additively_after_i01
    ensure_chain(4)
    assert_operator scalar("SELECT count(*) FROM report_versions").to_i, :>=, 1, "the I02 fixtures landed"
  end

  def test_the_i03_delta_applies_additively_after_i01_and_i02
    ensure_chain(6)
    assert_operator scalar("SELECT count(*) FROM embedding_models").to_i, :>=, 1, "the I03 registry landed"
  end

  def test_the_seed_contract_minimums_are_the_scripts_own
    # The scripts' own minimums, each stage's set on a CLONE of the template
    # frozen at that stage (the shell scripts' per-stage state, copied rather
    # than rebuilt). Minimums parsed from the scripts at run time — never a
    # frozen count.
    minimums = %w[I01-core-model I02-cross-quest I03-retrieval].zip([2, 4, 6])
              .flat_map do |iter, stage|
                ensure_chain(stage)
                # Clone from THIS stage's snapshot — taken as the ladder passed the stage,
                # whatever the method order — so each stage's minimums are asserted against
                # a template frozen AT THAT STAGE (I29 judge-applied ruled deviation,
                # 2026-12-05 — notes/escalation-20261205T1600Z-i29-judge-sweep-anchor-and-stage-clones.md:
                # cloning the template after all three ensure_chain calls asserted I01/I02
                # against the fully-chained state).
                clone = clone_template("#{TEMPLATE.sub(/_test\z/, "")}_minimums_#{iter[0, 3].downcase}_test", stage_snapshot(stage))
                script_minimums(iter).map do |name, select_sql|
                  [iter, stage, name, select_sql, clone]
                end
              end
    assert_operator minimums.size, :>=, 20, "the three scripts' own minimum count (parsed, never frozen)"
    clones = minimums.map(&:last).uniq
    begin
      minimums.group_by { |iter, stage, _name, _select, _clone| [iter, stage] }
              .each do |(iter, _stage), stage_minimums|
        clone = stage_minimums.first.last
        stage_minimums.each do |_iter, _stage, name, select_sql, _clone|
          assert_equal "t", clone_scalar(clone, "SELECT (#{select_sql})"),
                       "seed-contract minimum '#{name}' (#{iter}) failed against its own stage's chain"
        end
      end
    ensure
      clones.each { |c| system("dropdb", "--if-exists", c, out: File::NULL, err: File::NULL) }
    end
  end

  # One script's own assert tuples, parsed from its check-ddl.sh heredoc at
  # run time with a balanced-paren scan (the tuples span lines and nest
  # parens, so no regex shortcut).
  def script_minimums(iter)
    text = File.read(File.join(DesignCensus.iteration(iter), "artifacts", "check-ddl.sh"))
    heredoc = text[/<<'SQL'[^\n]*\n(.*)\nSQL\n/m, 1].to_s
    tuples = []
    pos = 0
    while (start = heredoc.index("('", pos))
      name_end = heredoc.index("',", start + 2)
      break if name_end.nil?

      name = heredoc[(start + 2)...name_end]
      open = heredoc.index("(", name_end + 2)
      break if open.nil?

      depth = 0
      close = open
      open.upto(heredoc.length - 1) do |i|
        depth += 1 if heredoc[i] == "("
        if heredoc[i] == ")"
          depth -= 1
          close = i
          break if depth.zero?
        end
      end
      break unless depth.zero?

      inner = heredoc[(open + 1)...close]
      tuples << [name, inner] if inner.start_with?("SELECT")
      pos = close + 1
    end
    tuples
  end

  private

  # A fresh scratch clone of `source` (the template, or a stage's snapshot) —
  # `createdb -T` refuses a template a backend is touching: neither the template
  # nor a snapshot is ever connected to, only applied to by psql subprocesses.
  def clone_template(name, source = TEMPLATE)
    system("dropdb", "--if-exists", name, out: File::NULL, err: File::NULL)
    raise "could not clone #{source} → #{name}" unless system("createdb", "-T", source, name, out: File::NULL)

    name
  end

  SNAPSHOT_STAGES = [2, 4, 6].freeze

  # The snapshot taken AS THE LADDER PASSED this stage (createdb -T of the
  # template right after the stage's step applied — before any later step), so
  # the minimums see the shell scripts' own per-stage state in any method order.
  def stage_snapshot(stage)
    ensure_chain(stage)
    snapshot = "#{TEMPLATE.sub(/_test\z/, "")}_tpl#{stage}_test"
    raise "stage #{stage}'s snapshot is missing — the ladder snapshots every stage it passes" unless database_exists?(snapshot)

    snapshot
  end

  def ensure_chain(stage)
    ensure_db! unless database_exists?(TEMPLATE)
    CHAIN.each do |no, path|
      next if no <= self.class.applied_stage
      break if no > stage

      psql_file!(path)
      self.class.applied_stage = no
      next unless SNAPSHOT_STAGES.include?(no)

      snapshot = "#{TEMPLATE.sub(/_test\z/, "")}_tpl#{no}_test"
      next if database_exists?(snapshot)

      raise "could not snapshot #{TEMPLATE} → #{snapshot}" unless system("createdb", "-T", TEMPLATE, snapshot, out: File::NULL)

      self.class.instance_variable_get(:@snapshot_list) << snapshot
    end
  end

  def drop_scratch!
    system("dropdb", "--if-exists", TEMPLATE, out: File::NULL, err: File::NULL)
  end

  def ensure_db!
    drop_scratch!
    raise "could not create template #{TEMPLATE}" unless system("createdb", TEMPLATE, out: File::NULL)

    register_cleanup_once
    psql!("CREATE EXTENSION vector")
    self.class.applied_stage = 0
  end

  def database_exists?(name)
    system("psql", "-X", "-q", "-d", name, "-c", "SELECT 1", out: File::NULL, err: File::NULL)
  end

  def psql!(sql)
    system("psql", "-X", "-v", "ON_ERROR_STOP=1", "-q", "-d", TEMPLATE, "-c", sql) ||
      raise("scratch SQL failed: #{sql[0, 80]}")
  end

  def psql_file!(path)
    system("psql", "-X", "-v", "ON_ERROR_STOP=1", "-q", "-d", TEMPLATE, "-f", path) ||
      raise("the design DDL step failed: #{path}")
  end

  def scalar(sql)
    IO.popen(["psql", "-X", "-At", "-d", TEMPLATE, "-c", sql], &:read).strip
  end

  def clone_scalar(db, sql)
    IO.popen(["psql", "-X", "-At", "-d", db, "-c", sql], &:read).strip
  end

  # Drop the template when THIS class has finished its process (the ladder
  # memo dies with the process; the at_exit runs after Minitest's own).
  def register_cleanup_once
    return if self.class.instance_variable_get(:@cleanup_registered)

    self.class.instance_variable_set(:@cleanup_registered, true)
    self.class.instance_variable_set(:@snapshot_list, [])
    klass = self.class
    scratch = TEMPLATE
    at_exit do
      (klass.instance_variable_get(:@snapshot_list) || []).each do |name|
        system("dropdb", "--if-exists", name, out: File::NULL, err: File::NULL)
      end
      system("dropdb", "--if-exists", scratch, out: File::NULL, err: File::NULL)
    end
  end
end
