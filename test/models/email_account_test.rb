# frozen_string_literal: true

require "test_helper"

class EmailAccountTest < ActiveSupport::TestCase
  test "validates required attributes" do
    acc = EmailAccount.new
    assert_not acc.valid?
    assert_includes acc.errors[:name], "can't be blank"
    assert_includes acc.errors[:email], "can't be blank"
  end

  test "enforces unique email address" do
    EmailAccount.create!(name: "First", email: "unique@example.com")
    dup = EmailAccount.new(name: "Second", email: "unique@example.com")
    assert_not dup.valid?
    assert_includes dup.errors[:email], "has already been taken"
  end

  test "provides default taxonomy and settings" do
    acc = EmailAccount.create!(name: "Test Account", email: "test@example.com")
    assert_equal 0.85, acc.settings_data["auto_label_threshold"]
    assert_equal Carnelian::DEFAULT_MODEL_PRESET, acc.settings_data["model_preset"]
    assert_equal "gemma4-12b", acc.settings_data["model_preset"]
    assert_equal "gemma4-27b", acc.settings_data["deep_audit_model_preset"]
    assert_includes acc.allowed_labels, "Focus"
    assert_includes acc.allowed_labels, "Hold"
    assert_includes acc.allowed_labels, "Briefing"
    assert_includes acc.allowed_labels, "Suspect"
  end

  test "client returns MockClient in test environment" do
    acc = EmailAccount.create!(name: "Test Account", email: "client_test@example.com")
    assert_instance_of Carnelian::Gmail::MockClient, acc.client
  end

  test "encrypts sensitive tokens and secrets at rest" do
    acc = EmailAccount.create!(
      name: "Encrypted Account",
      email: "secure@example.com",
      access_token: "super-secret-access-token",
      refresh_token: "super-secret-refresh-token",
      client_secret: "super-secret-client-secret"
    )

    # In-memory decrypted access
    assert_equal "super-secret-access-token", acc.access_token
    assert_equal "super-secret-refresh-token", acc.refresh_token
    assert_equal "super-secret-client-secret", acc.client_secret

    # Verify raw database column holds encrypted ciphertext, not plaintext
    raw_record = ActiveRecord::Base.connection.select_one(
      "SELECT access_token, refresh_token, client_secret FROM email_accounts WHERE id = #{acc.id}"
    )
    refute_equal "super-secret-access-token", raw_record["access_token"]
    refute_equal "super-secret-refresh-token", raw_record["refresh_token"]
    refute_equal "super-secret-client-secret", raw_record["client_secret"]
  end
end
