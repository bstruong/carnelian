# frozen_string_literal: true

require "test_helper"

class ConfidenceThresholdTest < ActiveSupport::TestCase
  setup do
    @previous = ENV["CARNELIAN_CONFIDENCE_THRESHOLD"]
    ENV.delete("CARNELIAN_CONFIDENCE_THRESHOLD")
    @account = EmailAccount.create!(name: "Threshold", email: "threshold@example.com")
  end

  teardown do
    if @previous
      ENV["CARNELIAN_CONFIDENCE_THRESHOLD"] = @previous
    else
      ENV.delete("CARNELIAN_CONFIDENCE_THRESHOLD")
    end
  end

  test "uses the account auto_label_threshold when the env override is absent" do
    @account.settings_data = @account.settings_data.merge("auto_label_threshold" => 0.7)
    @account.save!

    assert_in_delta 0.7, Carnelian::ConfidenceThreshold.value(@account)
    assert_equal "high", Carnelian::ConfidenceThreshold.band(0.7, @account)
    assert_equal "review", Carnelian::ConfidenceThreshold.band(0.69, @account)
  end

  test "env CARNELIAN_CONFIDENCE_THRESHOLD wins over the account setting" do
    ENV["CARNELIAN_CONFIDENCE_THRESHOLD"] = "0.9"

    assert_in_delta 0.9, Carnelian::ConfidenceThreshold.value(@account)
    assert_equal "review", Carnelian::ConfidenceThreshold.band(0.89, @account)
  end
end
