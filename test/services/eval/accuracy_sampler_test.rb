# frozen_string_literal: true

require "test_helper"

class AccuracySamplerTest < ActiveSupport::TestCase
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    Carnelian::Inference::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Developer", email: "sampler@example.com")
    Carnelian::LabelInventorySync.new(@account).sync!
  end

  test "samples recent mail across strata and stores 12B dry-run predictions" do
    invoice = create_message("s-inv", "Invoice receipt", "Paid receipt", "Receipts")
    digest = create_message("s-dig", "Weekly newsletter", "Digest list", "Digests")
    other = create_message("s-oth", "Hello there", "Checking in", nil)

    rows = Carnelian::Eval::AccuracySampler.call(account: @account, limit: 3)

    assert_equal 3, rows.size
    assert_equal %w[Digests Receipts unlabeled].sort, rows.map(&:stratum).sort
    receipt = AccuracySample.find_by!(email_message: invoice)
    assert_equal [ "Receipts" ], receipt.predicted_labels_data
    assert_equal "gemma4-12b", receipt.model_id
    assert_equal [ "Digests" ], AccuracySample.find_by!(email_message: digest).predicted_labels_data
    assert_empty AccuracySample.find_by!(email_message: other).predicted_labels_data
    assert_empty @account.client.applied_labels_log
  end

  test "skips messages that were already sampled" do
    message = create_message("s-skip", "Invoice receipt", "Paid receipt", "Receipts")
    Carnelian::Eval::AccuracySampler.call(account: @account, limit: 1)

    assert_no_difference("AccuracySample.count") do
      Carnelian::Eval::AccuracySampler.call(account: @account, limit: 1)
    end
    assert_equal 1, AccuracySample.where(email_message: message).count
  end

  def create_message(remote_id, subject, snippet, category)
    message = EmailMessage.create!(
      email_account: @account, remote_id: remote_id, sender: "sender@example.com",
      subject: subject, snippet: snippet, received_at: Time.current, remote_labels_data: [ "INBOX" ]
    )
    if category
      TriageRecord.create!(
        email_account: @account, email_message: message, category: category,
        status: TriageRecord::STATUS_AUTO_LABELED, destination: "hold",
        queue_state: TriageRecord::QUEUE_OPEN, confidence: 0.9
      )
    end
    message
  end
end
