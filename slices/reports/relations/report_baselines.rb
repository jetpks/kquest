# frozen_string_literal: true

module Reports
  module Relations
    # The quest's PROMISE (I55 `frozen-artifact`, Spec §S3): the row that names
    # the `v000-baseline-…` artifact written at Finalize — one per quest
    # (`uq_report_baselines_quest`). `infer: true` like its two siblings; no
    # repo, because there is no `by_pk` consumer (`Kquest::Queries::ReportBaseline`
    # is the ONE reader and the ONE writer of this table).
    class ReportBaselines < Kquest::DB::Relation
      schema(:report_baselines, infer: true, as: :report_baselines)
    end
  end
end
