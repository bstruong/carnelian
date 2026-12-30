# frozen_string_literal: true

require "test_helper"

class YearlyLeadPipelineJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    Carnelian::Inference::Factory.reset_mock!
    @dir = Dir.mktmpdir("carnelian-yearly-job")
    @account = EmailAccount.create!(
      name: "YearlyPipeline",
      email: "yearly_pipeline@example.com",
      settings: EmailAccount::DEFAULT_SETTINGS.to_json
    )
  end

  teardown do
    FileUtils.remove_entry(@dir) if @dir && Dir.exist?(@dir)
  end

  test "chains the next year until end_year" do
    assert_enqueued_with(job: YearlyLeadPipelineJob, args: [ 2024, { end_year: 2025, model: "gemma4-12b", limit: 10, artifact_dir: @dir } ]) do
      YearlyLeadPipelineJob.perform_now(2023, end_year: 2025, model: "gemma4-12b", limit: 10, artifact_dir: @dir)
    end
  end

  test "does not enqueue past end_year" do
    assert_no_enqueued_jobs(only: YearlyLeadPipelineJob) do
      YearlyLeadPipelineJob.perform_now(2025, end_year: 2025, model: "gemma4-12b", limit: 10, artifact_dir: @dir)
    end
  end

  test "defaults omitted model to the shared 12b preset" do
    pipeline = Carnelian::YearlyLeadPipeline.new(year: 2024, accounts: [ @account ], artifact_dir: @dir)
    assert_equal Carnelian::DEFAULT_MODEL_PRESET, pipeline.model
    assert_equal "gemma4-12b", pipeline.model
  end
end
