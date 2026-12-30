# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class EvalRunnerTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Developer", email: "eval-runner@example.com")
  end

  test "scores a synthetic golden set without persisting messages" do
    Dir.mktmpdir do |dir|
      path = File.join(dir, "golden.jsonl")
      File.write(path, golden_line)
      report = Carnelian::Eval::Runner.call(path: path, threshold: 0.85)

      assert_equal 1, report[:n]
      assert_operator report[:accuracy], :>=, 0.0
      assert_operator report[:needs_review_rate], :>=, 0.0
      assert report[:model_id].present?
      assert_equal 0, @account.email_messages.count
    end
  end

  test "scores database corrections without a golden-set path" do
    message = EmailMessage.create!(
      email_account: @account, remote_id: "eval-db-1", sender: "billing@example.com",
      subject: "Invoice receipt", snippet: "Your payment receipt", received_at: Time.current
    )
    Correction.create!(
      email_account: @account, email_message: message,
      from_labels_data: [ "Receipts" ], to_labels_data: [ "Receipts" ], source: "review_confirm"
    )

    report = Carnelian::Eval::Runner.call(path: nil, threshold: 0.85)
    assert_equal 1, report[:n]
    assert_equal 1, @account.email_messages.count
  end

  test "fails loud when the golden-set account is missing" do
    Dir.mktmpdir do |dir|
      path = File.join(dir, "golden.jsonl")
      File.write(path, golden_line(account: "MissingInbox"))
      error = assert_raises(Carnelian::Eval::Runner::Error) { Carnelian::Eval::Runner.call(path: path) }
      assert_match(/not configured/, error.message)
    end
  end

  def golden_line(account: "Developer")
    {
      "id" => "syn-sec",
      "account" => account,
      "from" => "Google <no-reply@accounts.google.com>",
      "subject" => "Security alert",
      "snippet" => "A new sign-in on Windows",
      "body" => "A new sign-in on Windows",
      "labels" => [ "Security" ]
    }.to_json
  end
end
