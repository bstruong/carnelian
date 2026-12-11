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
