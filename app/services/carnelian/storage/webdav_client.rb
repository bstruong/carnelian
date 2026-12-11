# frozen_string_literal: true

require "faraday"
require "uri"

# Register WebDAV HTTP verbs in Faraday
Faraday::Connection::METHODS << :mkcol unless Faraday::Connection::METHODS.include?(:mkcol)
Faraday::Connection::METHODS << :propfind unless Faraday::Connection::METHODS.include?(:propfind)

module Carnelian
  module Storage
    class WebdavClient
      DEFAULT_BASE_URL = "http://127.0.0.1:8081"
      DEFAULT_REMOTE_DIR = "Carnelian-Exports"

      attr_reader :base_url, :username, :password, :timeout

      def initialize(base_url: nil, username: nil, password: nil, timeout: 30)
        @base_url = (base_url || ENV["NEXTCLOUD_URL"] || Rails.application.credentials.dig(:nextcloud, :url) || DEFAULT_BASE_URL).chomp("/")
        @username = username || ENV["NEXTCLOUD_USER"] || Rails.application.credentials.dig(:nextcloud, :username) || "carnelian"
        @password = password || ENV["NEXTCLOUD_PASSWORD"] || Rails.application.credentials.dig(:nextcloud, :password)
        @timeout = timeout
      end

      # Uploads a local file to the Nextcloud user's WebDAV folder
      def upload_file(local_path, remote_folder: DEFAULT_REMOTE_DIR, remote_filename: nil)
        raise Errno::ENOENT, "Local file not found: #{local_path}" unless File.exist?(local_path)

        filename = remote_filename || File.basename(local_path)
        ensure_folder!(remote_folder) if remote_folder.present?

        remote_path = [dav_root_path, remote_folder, filename].compact.reject(&:empty?).join("/")
        file_content = File.binread(local_path)

        res = connection.put(remote_path) do |req|
          req.headers["Content-Type"] = mime_type_for(filename)
          req.headers["Content-Length"] = file_content.bytesize.to_s
          req.body = file_content
        end

        unless [200, 201, 204].include?(res.status)
          raise "WebDAV upload failed with status #{res.status}: #{res.body}"
        end

        {
          success: true,
          status: res.status,
          remote_path: remote_path,
          url: "#{base_url}#{remote_path}"
        }
      end

      # Ensures a collection (folder) exists via MKCOL
      def ensure_folder!(folder_name)
        return true if folder_name.blank?

        folder_path = "#{dav_root_path}/#{folder_name.sub(%r{\A/}, '').sub(%r{/\z}, '')}"
        res = connection.run_request(:mkcol, folder_path, nil, nil)

        # 201 Created, 405 Method Not Allowed (already exists)
        if [201, 405].include?(res.status)
          true
        else
          # Fallback check or raise
          raise "Failed to create remote directory #{folder_path} (status #{res.status})" unless res.status == 301 || res.status == 200
          true
        end
      end

      private

      def dav_root_path
        "/remote.php/dav/files/#{URI.encode_www_form_component(username)}"
      end

      def connection
        @connection ||= Faraday.new(url: base_url) do |f|
          f.options.timeout = timeout
          f.options.open_timeout = 5
          f.request :authorization, :basic, username, password if password.present?
          # Disable strict SSL verification for local self-signed homelab CA if needed
          f.ssl.verify = false if ENV["CARNELIAN_STORAGE_INSECURE_SSL"] == "true" || ENV["BETA_STORAGE_INSECURE_SSL"] == "true"
          f.adapter Faraday.default_adapter
        end
      end

      def mime_type_for(filename)
        case File.extname(filename).downcase
        when ".csv"  then "text/csv"
        when ".md"   then "text/markdown"
        when ".json" then "application/json"
        when ".xlsx" then "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        else "application/octet-stream"
        end
      end
    end
  end
end
