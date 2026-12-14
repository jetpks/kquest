# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/outline_fixtures"
require "json"

# THE CONTRACTION IS A QUERY: NOTHING IS STORED (I49 `contracted-outline`;
# BRIEF §6 L17; I49 G-notes; §S1.2/§AC6). The outline is recomputed at READ
# time from `v_question` + `chapters` + `Theta` — no column, no table, no view,
# no migration — so a question inserted by anything (a tool, a fixture, another
# reader) changes the NEXT read, and closing a question changes the next read's
# number, with no writer anywhere. The DDL arm (`git status --porcelain --
# config/db/structure.sql config/db/migrate` empty) is the gate's; this file
# proves the DERIVEDNESS that arm protects.
class OutlineDerivedTest < Minitest::Test
  include OutlineFixtures

  def setup = outline_setup
  def teardown = outline_teardown
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  READER = File.expand_path("../../lib/kquest/queries/contracted_outline.rb", __dir__)
  STRUCTURE = File.expand_path("../../config/db/structure.sql", __dir__)

  # The reader is a pure function of the graph: two reads of the same graph
  # are equal, byte for byte through the JSON the surfaces send.
  def test_the_same_graph_reads_the_same_twice
    ch = chapter(position: 1)
    head = question(need: "the fork", at: -500, chapter_id: ch)
    question(need: "one branch", at: -400, parent_id: head)
    question(need: "another branch", at: -300, parent_id: head)

    first = outline
    second = outline
    assert_equal first, second
    assert_equal JSON.generate(first), JSON.generate(second), "not even the key order moves"
  end

  # A question written by NOBODY'S reader appears in the next read: the
  # document is derived at read time, never cached, never stored.
  def test_a_directly_inserted_question_changes_the_next_read
    ch = chapter(position: 1)
    head = question(need: "the fork", at: -500, chapter_id: ch)
    question(need: "one branch", at: -400, parent_id: head)
    assert_equal ["1", "1.1"], outline[:sections].map { |s| s[:address] },
                 "a head with one child contracts into its own section"

    question(need: "a branch nobody's reader wrote", at: -300, parent_id: head)

    assert_equal ["1", "1.1", "1.1.1", "1.1.2"], outline[:sections].map { |s| s[:address] },
                 "the second child FORKS the head: the next read sees the new shape"
    assert_equal "a branch nobody's reader wrote", outline[:sections].last[:title]
  end

  # Closing a question moves the next read's NUMBER (and no address).
  def test_closing_a_question_changes_the_next_read
    ch = chapter(position: 1)
    head = question(need: "the fork", at: -500, chapter_id: ch)
    elder = question(need: "the elder branch", at: -400, parent_id: head)
    question(need: "the younger branch", at: -300, parent_id: head)

    before = outline
    assert_equal "fresh", before[:sections].find { |s| s[:address] == "1.1.1" }[:section]
    assert_equal 0, before[:totals][:settled]

    close_question(elder)

    after = outline
    assert_equal "settled", after[:sections].find { |s| s[:address] == "1.1.1" }[:section]
    assert_equal 1, after[:totals][:settled], "the number follows the graph's closure fact"
    assert_equal before[:sections].map { |s| s[:address] }, after[:sections].map { |s| s[:address] },
                 "and no address moves with it"
  end

  # No relation holds the outline, and no DDL change could: the artifact is
  # not in the schema at all. (The gate's byte-identity arm is the real proof;
  # this is the same fact read from the reader's side.)
  def test_no_relation_holds_the_outline
    structure = File.read(STRUCTURE)
    %w[contracted_outline outline_sections outline_section v_outline].each do |name|
      refute_match(/\b#{name}\b/, structure, "#{name} is not a relation this machine has")
    end
    assert_empty(conn.tables.map(&:to_s).grep(/outline/),
                 "no table, view or matview carries the outline")
  end

  # The object that computes it never writes: no insert, no update, no
  # delete, no dataset import — the payload is a read from first line to
  # last (the S1.2 "the object never writes" clause, mechanically).
  def test_the_reader_never_writes
    source = File.read(READER)
    refute_match(/\.(insert|insert_conflict|update|delete|multi_insert|import|truncate)\b/, source,
                 "the ONE reader writes nothing")
    refute_match(/\.transaction\b/, source, "and opens no transaction to write in")
  end
end

Minitest.after_run { puts "OUTLINE_DERIVED_OK" }
