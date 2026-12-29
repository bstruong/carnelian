# frozen_string_literal: true

require "test_helper"

class EmailAccountDeveloperDefaultsTest < ActiveSupport::TestCase
  test "Developer inbox defaults job toggles when settings keys are absent" do
    account = EmailAccount.create!(name: "Developer", email: "dev-defaults@example.com")
    assert_equal true, account.settings_data["file_job_applications"]
    assert_equal true, account.settings_data["linkedin_dms_only"]
  end

  test "Personal inbox keeps job toggles off by default" do
    account = EmailAccount.create!(name: "Personal", email: "personal-defaults@example.com")
    assert_equal false, account.settings_data["file_job_applications"]
    assert_equal false, account.settings_data["linkedin_dms_only"]
    assert account.personal_inbox?
    assert_not account.developer_inbox?
  end

  test "personal_inbox? matches Personal name and Developer stays off" do
    personal = EmailAccount.create!(name: "Personal", email: "personal-flag@example.com")
    developer = EmailAccount.create!(name: "Developer", email: "dev-flag@example.com")
    other = EmailAccount.create!(name: "Dash Test", email: "dash-flag@example.com")

    assert personal.personal_inbox?
    assert_not developer.personal_inbox?
    assert_not other.personal_inbox?
  end

  test "explicit stored false on Developer is not overridden" do
    account = EmailAccount.create!(name: "Developer", email: "dev-explicit@example.com")
    account.settings_data = account.settings_data.merge(
      "file_job_applications" => false,
      "linkedin_dms_only" => false
    )
    account.save!
    account.reload
    assert_equal false, account.settings_data["file_job_applications"]
    assert_equal false, account.settings_data["linkedin_dms_only"]
  end
end
