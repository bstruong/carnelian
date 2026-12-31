require "application_system_test_case"

class AccuracyReviewTest < ApplicationSystemTestCase
  setup do
    Carnelian::Gmail::Factory.reset_mock!
    @account = EmailAccount.create!(name: "Accuracy UI", email: "accuracy_ui@example.com")
    Carnelian::LabelInventorySync.new(@account).sync!
    @message = EmailMessage.create!(
      email_account: @account, remote_id: "acc-ui-1", sender: "news@example.com",
      subject: "SYNTHETIC digest", snippet: "Weekly list", received_at: Time.current
    )
    @sample = AccuracySample.create!(
      email_account: @account, email_message: @message,
      predicted_labels_data: [ "Digests" ], confidence: 0.92,
      model_id: "gemma4-12b", stratum: "Digests", sampled_at: Time.current
    )
  end

  def test_changing_the_picker_updates_the_save_button_and_stores_an_override
    visit accuracy_path
    assert_button "Correct ✓ (Digests)"
    select "Receipts", from: "accuracy_label_#{@sample.id}"
    assert_text "Your answer: Receipts"
    assert_button "Save as Receipts"
    click_button "Save as Receipts"
    assert_text "Saved Receipts instead of Digests."
    assert_text "Last saved"
    click_button "Undo"
    assert_text "SYNTHETIC digest"
    assert_button "Correct ✓ (Digests)"
  end

  def test_keyboard_c_saves_the_picked_label_rather_than_the_prediction
    visit accuracy_path
    select "Receipts", from: "accuracy_label_#{@sample.id}"
    find("article.process-card").click
    find("body").send_keys("c")
    assert_text "Saved Receipts instead of Digests."
    assert_equal "review_override", Correction.find_by!(email_message: @message).source
  end

  def test_long_label_controls_stay_inside_the_card
    @sample.update!(predicted_labels_data: [ "Applications" ], stratum: "Applications")
    visit accuracy_path
    assert_button "Correct ✓ (Applications)"
    assert_no_selector ".label-pill"
    [ 1400, 900, 800 ].each do |width|
      page.driver.browser.manage.window.resize_to(width, 1000)
      inside = page.evaluate_script(<<~JS)
        (() => {
          const card = document.querySelector("article.accuracy-card")
          const box = card.getBoundingClientRect()
          return [...card.querySelectorAll("select, input[type=submit]")].every((el) => {
            const rect = el.getBoundingClientRect()
            return rect.left >= box.left - 1 && rect.right <= box.right + 1
          })
        })()
      JS
      assert inside, "picker and save button overflowed the card at #{width}px"
    end
  end

  def test_long_unbroken_subject_stays_in_the_left_column
    @message.update!(
      sender: "VeryLongSenderTokenWithoutSpaces_SYNTHETIC@example.com",
      subject: "SYNTHETIC_Document_shared_VeryLongUnbrokenSubjectToken_WithoutSpaces_0123456789",
      snippet: "https://example.com/very/long/path/SYNTHETIC_TOKEN_WITHOUT_SPACES_ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    )
    visit accuracy_path
    assert_text "SYNTHETIC_Document_shared_VeryLongUnbrokenSubjectToken_WithoutSpaces_0123456789"
    [ 1400, 900, 800 ].each do |width|
      page.driver.browser.manage.window.resize_to(width, 1000)
      inside = page.evaluate_script(<<~JS)
        (() => {
          const card = document.querySelector("article.accuracy-card")
          const mail = card.querySelector(".accuracy-mail")
          const answer = card.querySelector(".accuracy-answer")
          const cardBox = card.getBoundingClientRect()
          const mailBox = mail.getBoundingClientRect()
          const answerBox = answer.getBoundingClientRect()
          const stacked = answerBox.top >= mailBox.bottom - 1
          const nodes = [...mail.querySelectorAll("h2, h2 a, p"), answer, ...answer.querySelectorAll("select, input")]
          return nodes.every((el) => {
            const rect = el.getBoundingClientRect()
            const inCard = rect.left >= cardBox.left - 1 && rect.right <= cardBox.right + 1
            const clearOfAnswer = stacked || rect.right <= answerBox.left + 1 || el === answer || answer.contains(el)
            return inCard && clearOfAnswer && el.scrollWidth <= el.clientWidth + 1
          })
        })()
      JS
      assert inside, "long subject or snippet overlapped the answer column at #{width}px"
    end
  end
end
