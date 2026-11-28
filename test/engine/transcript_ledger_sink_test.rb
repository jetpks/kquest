# frozen_string_literal: true

require_relative "../test_helper"
require "shrine/storage/file_system"

# The FileSink root resolution (2026-11-27 shakedown finding): 20 iterations
# of suites never exercised build_sink's non-test branch because test envs use
# MemorySink — the first real dev worker crashed on Shrine 3's FileSystem,
# which exposes #directory, not the Shrine 2 #root the code reached for.
# storage_root must resolve across the Shrine generations the uploader has
# run under, and fail LOUD on a storage it cannot resolve.
class TranscriptLedgerSinkTest < Minitest::Test
  def test_resolves_the_shrine3_filesystem_directory
    storage = Shrine::Storage::FileSystem.new("tmp/sink-resolution-test")
    assert_equal Pathname("tmp/sink-resolution-test").expand_path,
                 Kquest::Engine::TranscriptLedger.storage_root(storage)
  end

  def test_resolves_the_legacy_folder_and_root_names
    legacy = Struct.new(:folder).new(Pathname("/legacy/folder"))
    assert_equal Pathname("/legacy/folder"),
                 Kquest::Engine::TranscriptLedger.storage_root(legacy)
    shrine2 = Struct.new(:root).new(Pathname("/legacy/root"))
    assert_equal Pathname("/legacy/root"),
                 Kquest::Engine::TranscriptLedger.storage_root(shrine2)
  end

  def test_raises_loud_on_an_unresolvable_storage
    assert_raises(ArgumentError) do
      Kquest::Engine::TranscriptLedger.storage_root(Object.new)
    end
  end
end
