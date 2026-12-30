# frozen_string_literal: true

require "test_helper"

class AccuracyReviewsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Accuracy Test", email: "accuracy_test@example.com")
    Carnelian::LabelInventorySync.new(@account).sync!
    @message = EmailMessage.create!(
      email_account: @account, remote_id: "acc-1", sender: "news@example.com",
      subject: "SYNTHETIC digest", snippet: "Weekly list", received_at: Time.current
    )
    @sample = AccuracySample.create!(
      email_account: @account, email_message: @message,
      predicted_labels_data: [ "Digests" ], confidence: 0.92,
      model_id: "gemma4-12b", stratum: "Digests", sampled_at: Time.current
    )
  end

  test "lists sampled mail with the predicted label" do
    get accuracy_path

    assert_response :success
    assert_select ".command-title", text: "Accuracy review"
    assert_select "h2", text: "SYNTHETIC digest"
    assert_select ".accuracy-answer", text: /Predicted:\s*Digests/
    assert_select ".label-pill", count: 0
    assert_select "[aria-label='Hand-off progress']", text: /200 reviewed/
  end

  def test_lists_one_save_action_that_names_the_predicted_label
    get accuracy_path

    assert_select "input[type=submit][value=?]", "Correct ✓ (Digests)"
    assert_select "[data-accuracy-review-target=chosen]", text: /Your answer:\s*Digests/
    assert_select "input[type=submit][value='Save label']", count: 0
    assert_select "button", text: "Confirm", count: 0
  end

  test "confirm saves a deletable correction without writing Gmail" do
    post confirm_accuracy_path(@sample)

    assert_redirected_to accuracy_path
    correction = Correction.find_by!(email_message: @message)
    assert_equal "review_confirm", correction.source
    assert_equal [ "Digests" ], correction.to_labels_data
    assert_empty @account.client.applied_labels_log
    assert_not_includes AccuracySample.pending_review, @sample
  end

  test "pick label saves an override correction for an existing label" do
    post pick_label_accuracy_path(@sample), params: { label: "Receipts" }

    assert_redirected_to accuracy_path
    correction = Correction.find_by!(email_message: @message)
    assert_equal "review_override", correction.source
    assert_equal [ "Receipts" ], correction.to_labels_data
    assert_empty @account.client.applied_labels_log
  end

  test "pick label refuses a name that is not an existing account label" do
    post pick_label_accuracy_path(@sample), params: { label: "Brand New Label" }

    assert_redirected_to accuracy_path
    assert_nil Correction.find_by(email_message: @message)
  end

  test "deleting a correction returns the sample to review" do
    post confirm_accuracy_path(@sample)
    correction = Correction.find_by!(email_message: @message)

    delete accuracy_correction_path(correction)

    assert_redirected_to accuracy_path
    assert_nil Correction.find_by(id: correction.id)
    assert_includes AccuracySample.pending_review, @sample.reload
  end

  def test_confirm_with_a_different_existing_label_saves_an_override
    post confirm_accuracy_path(@sample), params: { label: "Receipts" }

    assert_redirected_to accuracy_path
    correction = Correction.find_by!(email_message: @message)
    assert_equal "review_override", correction.source
    assert_equal [ "Receipts" ], correction.to_labels_data
    assert_equal "Saved Receipts instead of Digests.", flash[:notice]
  end

  def test_confirm_with_the_predicted_label_saves_a_confirmation
    post confirm_accuracy_path(@sample), params: { label: "Digests" }

    correction = Correction.find_by!(email_message: @message)
    assert_equal "review_confirm", correction.source
    assert_equal [ "Digests" ], correction.to_labels_data
    assert_equal "Saved Digests as correct.", flash[:notice]
  end

  def test_confirm_refuses_a_label_that_is_not_an_existing_account_label
    post confirm_accuracy_path(@sample), params: { label: "Brand New Label" }

    assert_redirected_to accuracy_path
    assert_nil Correction.find_by(email_message: @message)
    assert_equal "Pick an existing label on this account.", flash[:alert]
  end
end
