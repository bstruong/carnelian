# frozen_string_literal: true

require "test_helper"

class WebdavClientTest < ActiveSupport::TestCase
  setup do
    @client = Carnelian::Storage::WebdavClient.new(
      base_url: "https://drive.example.com",
      username: "testuser",
      password: "testpassword"
    )
  end

  test "initializes with credentials and defaults" do
    assert_equal "https://drive.example.com", @client.base_url
    assert_equal "testuser", @client.username
    assert_equal "testpassword", @client.password
  end

  test "raises Errno::ENOENT if local file does not exist" do
    assert_raises(Errno::ENOENT) do
      @client.upload_file("/tmp/non_existent_file_xyz_123.csv")
    end
  end

  test "correctly builds WebDAV remote paths and handles successful upload" do
    temp_file = Tempfile.new(["test_export", ".csv"])
    temp_file.write("Date,Company\n2026-10-19,TestCorp\n")
    temp_file.flush

    # Stub MKCOL and PUT calls
    stub_adapter = Faraday::Adapter::Test::Stubs.new do |stub|
      stub.send(:new_stub, :mkcol, "/remote.php/dav/files/testuser/Carnelian-Exports") do
        [201, { "Content-Type" => "text/plain" }, "Created"]
      end
      stub.put("/remote.php/dav/files/testuser/Carnelian-Exports/test_export.csv") do
        [201, { "Content-Type" => "text/plain" }, "Created"]
      end
    end

    conn = Faraday.new do |f|
      f.adapter :test, stub_adapter
    end
    @client.instance_variable_set(:@connection, conn)

    result = @client.upload_file(temp_file.path, remote_filename: "test_export.csv")
    assert result[:success]
    assert_equal 201, result[:status]
    assert_equal "/remote.php/dav/files/testuser/Carnelian-Exports/test_export.csv", result[:remote_path]
  ensure
    temp_file.close!
  end

  test "handles existing remote folder gracefully on 405 Method Not Allowed" do
    stub_adapter = Faraday::Adapter::Test::Stubs.new do |stub|
      stub.send(:new_stub, :mkcol, "/remote.php/dav/files/testuser/Existing-Folder") do
        [405, {}, "Method Not Allowed"]
      end
    end

    conn = Faraday.new do |f|
      f.adapter :test, stub_adapter
    end
    @client.instance_variable_set(:@connection, conn)

    assert_nothing_raised do
      assert @client.ensure_folder!("Existing-Folder")
    end
  end
end
