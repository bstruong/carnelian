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

  def test_backfill_reclassifies_pending_rows_when_the_model_is_available
    ClassifyBackfillJob.perform_now

    @record.reload
    assert_not @record.classify_pending
    assert_equal "gemma4-12b", @record.model_id
    assert_equal TriageRecord::BAND_HIGH, @record.confidence_band
  end

  def test_backfill_leaves_pending_rows_untouched_when_the_model_is_down
    original = Carnelian::Eval::Classifier.method(:model_available?)
    Carnelian::Eval::Classifier.define_singleton_method(:model_available?) { false }

    assert_equal 0, ClassifyBackfillJob.perform_now
    assert @record.reload.classify_pending
  ensure
    Carnelian::Eval::Classifier.define_singleton_method(:model_available?, original)
  end

  def test_backfill_enqueues_a_follow_up_while_pending_classify_rows_remain
    extra = @account.email_messages.find_by!(remote_id: "msg-newsletter-promo-005")
    extra_record = Carnelian::TriageService.new(extra).triage!
    extra_record.update!(classify_pending: true, classified_at: nil, model_id: "deterministic", confidence_band: nil)

    assert_enqueued_with(job: ClassifyBackfillJob) do
      ClassifyBackfillJob.perform_now(limit: 1)
    end

    pending = TriageRecord.classify_pending.where(id: [ @record.id, extra_record.id ])
    assert_equal 1, pending.count
  end

  def test_default_backfill_batch_covers_one_history_poll_of_two_accounts
    assert_equal 50, ClassifyBackfillJob::DEFAULT_LIMIT
    assert_operator ClassifyBackfillJob::DEFAULT_LIMIT, :>=, 25 * 2
  end
end
