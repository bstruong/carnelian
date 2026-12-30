# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class GoldenSetTest < ActiveSupport::TestCase
  ROW = {
    "id" => "syn-1",
    "account" => "Developer",
    "from" => "Store <orders@shop.example>",
    "subject" => "Thanks for your order",
    "labels" => []
  }.freeze

  test "loads a synthetic jsonl golden set from outside the repo" do
    Dir.mktmpdir do |dir|
      path = File.join(dir, "golden.jsonl")
      File.write(path, "#{ROW.to_json}\n")
      rows = Carnelian::Eval::GoldenSet.load(path)
      assert_equal 1, rows.size
      assert_equal "syn-1", rows.first["id"]
    end
  end

  test "loads confirmed corrections from the database when no path is set" do
    account = EmailAccount.create!(name: "Developer", email: "golden-db@example.com")
    message = EmailMessage.create!(
      email_account: account, remote_id: "gold-db-1", sender: "Store <orders@shop.example>",
      subject: "Thanks for your order", snippet: "Receipt", received_at: Time.current
    )
    Correction.create!(
      email_account: account, email_message: message,
      from_labels_data: [ "Receipts" ], to_labels_data: [ "Receipts" ], source: "review_confirm"
    )

    rows = Carnelian::Eval::GoldenSet.load("")
    assert_equal 1, rows.size
    assert_equal [ "Receipts" ], rows.first["labels"]
    assert_equal message.id, rows.first["email_message_id"]
  end

  test "fails loud when the database golden set is empty" do
    error = assert_raises(Carnelian::Eval::GoldenSet::Error) { Carnelian::Eval::GoldenSet.load("") }
    assert_match(/empty/, error.message)
  end

  test "fails loud on a malformed golden set row" do
    Dir.mktmpdir do |dir|
      path = File.join(dir, "golden.json")
      File.write(path, [ { "id" => "bad" } ].to_json)
      error = assert_raises(Carnelian::Eval::GoldenSet::Error) { Carnelian::Eval::GoldenSet.load(path) }
      assert_match(/missing/, error.message)
    end
  end

  test "refuses a golden set path inside the git work tree" do
    path = Rails.root.join("eval-should-not-exist.json")
    File.write(path, [ ROW ].to_json)
    error = assert_raises(Carnelian::Eval::GoldenSet::Error) { Carnelian::Eval::GoldenSet.load(path.to_s) }
    assert_match(/outside the git work tree/, error.message)
  ensure
    FileUtils.rm_f(path) if path
  end
end
