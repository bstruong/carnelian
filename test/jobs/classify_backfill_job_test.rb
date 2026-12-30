# frozen_string_literal: true

require "test_helper"

class ClassifyBackfillJobTest < ActiveJob::TestCase
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    Carnelian::Inference::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Backfill Classify", email: "backfill-classify@example.com")
    Carnelian::SyncService.new(@account).sync!(limit: 10)
    @message = @account.email_messages.find_by!(remote_id: "msg-invoice-fin-003")
    @record = Carnelian::TriageService.new(@message).triage!
    @record.update!(classify_pending: true, classified_at: nil, model_id: "deterministic", confidence_band: nil)
  end

  test "backfill reclassifies pending rows when the model is available" do
    ClassifyBackfillJob.perform_now

    @record.reload
    assert_not @record.classify_pending
    assert_equal "gemma4-12b", @record.model_id
    assert_equal TriageRecord::BAND_HIGH, @record.confidence_band
  end

  test "backfill leaves pending rows untouched when the model is down" do
    original = Carnelian::Eval::Classifier.method(:model_available?)
    Carnelian::Eval::Classifier.define_singleton_method(:model_available?) { false }

    assert_equal 0, ClassifyBackfillJob.perform_now
    assert @record.reload.classify_pending
  ensure
    Carnelian::Eval::Classifier.define_singleton_method(:model_available?, original)
  end

  test "backfill enqueues a follow-up while pending classify rows remain" do
    extra = @account.email_messages.find_by!(remote_id: "msg-newsletter-promo-005")
    extra_record = Carnelian::TriageService.new(extra).triage!
    extra_record.update!(classify_pending: true, classified_at: nil, model_id: "deterministic", confidence_band: nil)

    assert_enqueued_with(job: ClassifyBackfillJob) do
      ClassifyBackfillJob.perform_now(limit: 1)
    end

    pending = TriageRecord.classify_pending.where(id: [ @record.id, extra_record.id ])
    assert_equal 1, pending.count
  end

  test "default backfill batch covers one History poll of two accounts" do
    assert_equal 50, ClassifyBackfillJob::DEFAULT_LIMIT
    assert_operator ClassifyBackfillJob::DEFAULT_LIMIT, :>=, 25 * 2
  end
end
