# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class EvalGateTest < ActiveSupport::TestCase
  setup do
    EmailAccount.create!(name: "Developer", email: "eval-gate@example.com")
    @dir = Dir.mktmpdir
    @golden = File.join(@dir, "golden.jsonl")
    File.write(@golden, {
      "id" => "syn-sec", "account" => "Developer",
      "from" => "Google <no-reply@accounts.google.com>",
      "subject" => "Security alert", "snippet" => "A new sign-in on Windows",
      "body" => "A new sign-in on Windows", "labels" => [ "Security" ]
    }.to_json)
    @report = File.join(@dir, "report.json")
    @baseline = File.join(@dir, "baseline.json")
  end

  teardown do
    FileUtils.remove_entry(@dir) if @dir && File.directory?(@dir)
  end

  test "fails closed when no baseline exists" do
    error = assert_raises(Carnelian::Eval::Gate::Error) { gate_call }
    assert_match(/baseline is missing/, error.message)
  end

  test "writes a baseline when the operator accepts the first run" do
    result = gate_call(accept_baseline: true)
    assert result[:gated]
    assert result[:baseline_written]
    saved = JSON.parse(File.read(@baseline))
    assert saved.key?("accuracy")
    refute saved.key?("rows")
  end

  test "blocks a change when accuracy regresses beyond tolerance" do
    File.write(@baseline, { "accuracy" => 1.0 }.to_json)
    File.write(@golden, {
      "id" => "syn-miss", "account" => "Developer",
      "from" => "Google <no-reply@accounts.google.com>",
      "subject" => "Security alert", "snippet" => "A new sign-in on Windows",
      "body" => "A new sign-in on Windows", "labels" => [ "EvalMismatch" ]
    }.to_json)
    error = assert_raises(Carnelian::Eval::Gate::Regression) { gate_call }
    assert_match(/accuracy dropped/, error.message)
  end

  def gate_call(accept_baseline: false)
    Carnelian::Eval::Gate.call(path: @golden, report_path: @report, baseline_path: @baseline,
      accept_baseline: accept_baseline)
  end
end
