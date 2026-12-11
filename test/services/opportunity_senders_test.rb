# frozen_string_literal: true

require "test_helper"

class OpportunitySendersTest < ActiveSupport::TestCase
  setup do
    Carnelian::OpportunitySenders.reset!
  end

  teardown do
    Carnelian::OpportunitySenders.reset!
  end

  test "loads recruiter allow emails from yaml" do
    assert Carnelian::OpportunitySenders.allow_email?("josh@talent.example")
    assert Carnelian::OpportunitySenders.allow_email?("JOE@AGENCY.EXAMPLE")
    assert Carnelian::OpportunitySenders.allow_email?("che@search.example")
    assert Carnelian::OpportunitySenders.allow_email?("jon@careers.example")
    assert Carnelian::OpportunitySenders.allow_email?("vannaro@quanta.example")
    assert_not Carnelian::OpportunitySenders.allow_email?("random@example.com")
  end

  test "loads non-opportunity deny emails including synthetic clinical and family" do
    assert Carnelian::OpportunitySenders.deny_email?("clinical@therapy.example")
    assert Carnelian::OpportunitySenders.deny_email?("relative@family.example")
    assert_not Carnelian::OpportunitySenders.deny_email?("josh@talent.example")
  end

  test "denies synthetic clinical and family by display name even with unknown addresses" do
    assert Carnelian::OpportunitySenders.deny_name?("Ada Clinical <other@example.com>")
    assert Carnelian::OpportunitySenders.deny_name?('"Relative, Sam" <mom@example.com>')
    assert Carnelian::OpportunitySenders.deny_name?("Sam Relative <mom@example.com>")
    assert_not Carnelian::OpportunitySenders.deny_name?("Karthik <karthik@hire.example>")
    assert_not Carnelian::OpportunitySenders.deny_name?("Sam <recruiter@example.com>")
    assert_not Carnelian::OpportunitySenders.deny_name?("Ada <recruiter@example.com>")
  end

  test "denies Clera Built In and Wellfound alert domains" do
    assert Carnelian::OpportunitySenders.deny_domain?("jobs@mail.getclera.com")
    assert Carnelian::OpportunitySenders.deny_domain?("noreply@builtin.com")
    assert Carnelian::OpportunitySenders.deny_domain?("team@hi.wellfound.com")
  end

  test "loads agency allow domains from yaml" do
    assert Carnelian::OpportunitySenders.allow_domain?("talent.example")
    assert Carnelian::OpportunitySenders.allow_domain?("jon@careers.example")
    assert Carnelian::OpportunitySenders.allow_domain?("search.example")
    assert Carnelian::OpportunitySenders.allow_domain?("hire.example")
    assert Carnelian::OpportunitySenders.allow_email?("karthik@hire.example")
    assert_not Carnelian::OpportunitySenders.allow_domain?("example.com")
  end
end
