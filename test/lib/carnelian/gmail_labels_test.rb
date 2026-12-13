# frozen_string_literal: true

require "test_helper"

class Carnelian::GmailLabelsTest < ActiveSupport::TestCase
  test "categories are the six flat Gmail names" do
    assert_equal %w[Interviews Recruiters Applications Digests Events Security], Carnelian::GmailLabels::CATEGORIES
  end

  test "protected_name covers Employers and Keep trees" do
    assert Carnelian::GmailLabels.protected_name?("Employers")
    assert Carnelian::GmailLabels.protected_name?("Employers/Acme")
    assert Carnelian::GmailLabels.protected_name?("Keep")
    assert Carnelian::GmailLabels.protected_name?("Keep/Offers-Contracts")
    assert_not Carnelian::GmailLabels.protected_name?("Digests")
    assert_not Carnelian::GmailLabels.protected_name?("Focus")
  end
end
