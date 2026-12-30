# frozen_string_literal: true

require "test_helper"

class EmailAccountModelPresetTest < ActiveSupport::TestCase
  test "new accounts default model_preset to the shared 12b preset" do
    acc = EmailAccount.create!(name: "Preset Default", email: "preset_default@example.com")
    assert_equal Carnelian::DEFAULT_MODEL_PRESET, acc.settings_data["model_preset"]
    assert_equal "gemma4-12b", acc.settings_data["model_preset"]
    assert_equal "gemma4-27b", acc.settings_data["deep_audit_model_preset"]
  end
end
