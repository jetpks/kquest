# frozen_string_literal: true

# THE IDENTITY FIXTURE MINT (I52 `report-identity`; plan-20261127-v3-arc-2
# ENTRY 3 §S7.2).
#
# A fixture that fabricates a quest or a report version now fabricates an
# IDENTITY, because the schema no longer lets it do anything else: `quests.handle`
# is NOT NULL and `report_versions.id` IS the handle (§AC1 — "two identities
# forever is the thing this entry kills"). These are VALUES only, with no DB
# check: the CHECK and the case-insensitive unique index are the schema's law
# and `test/db/report_case_law_test.rb` / `test/db/quest_handle_test.rb`
# exercise them against the catalog, where a fixture that "helpfully" validated
# would hide the very refusal those tests prove.
#
# `body_key` is deliberately the seam's own function, not a re-spelled string:
# no test may hand-write a report address (§AC3), so a fixture cannot drift
# from the `location_for` shape it is supposed to be proving.
module IdentityFixtures
  module_function

  def handle(type)
    Kquest::Identity.mint(type)
  end

  # The parent's handle (a version row carries only the quest's uuid, §G4 D7).
  def quest_handle(conn, quest_id)
    conn[:quests].where(id: quest_id).get(:handle)
  end

  # The CHECK-law `body_blob_key` for a fabricated version — resolved from the
  # ONE writer of a report address.
  def body_key(conn, quest_id:, report_handle:, version_seq:)
    Kquest::BlobUploader.location_for(
      :report,
      quest_handle: quest_handle(conn, quest_id),
      report_handle: report_handle,
      version_seq: version_seq
    )
  end
end
