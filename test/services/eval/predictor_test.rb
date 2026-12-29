# frozen_string_literal: true

require "test_helper"

class EvalPredictorTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Developer", email: "eval-predictor@example.com")
  end

  test "predicts labels and confidence without persisting the message" do
    message = EmailMessage.new(
      email_account: @account, remote_id: "eval-sec-1",
      sender: "Google <no-reply@accounts.google.com>",
      subject: "Security alert", body_plain: "A new sign-in on Windows",
      snippet: "A new sign-in on Windows"
    )
    prediction = Carnelian::Eval::Predictor.predict(message, threshold: 0.85)

    assert_kind_of Array, prediction.labels
    assert_operator prediction.confidence, :>=, 0.0
    assert_includes [ true, false ], prediction.needs_review
    assert prediction.model_id.present?
    assert_equal 0, @account.email_messages.count
    unless defined?(Carnelian::Eval::Classifier)
      assert_includes prediction.labels, "Security"
      assert_equal false, prediction.needs_review
    end
  end

  test "marks Needs review when confidence is below the threshold" do
    message = EmailMessage.new(
      email_account: @account, remote_id: "eval-unknown-1",
      sender: "Pat <pat@unknown.example>",
      subject: "Hello", body_plain: "Checking in", snippet: "Checking in"
    )
    prediction = Carnelian::Eval::Predictor.predict(message, threshold: 0.99)

    assert_equal true, prediction.needs_review
  end
end
