# frozen_string_literal: true

class EmailImagesController < ApplicationController
  def show
    url = Carnelian::EmailImage.verify(params[:token])
    result = url && Carnelian::EmailImage.fetch(url)
    return head :not_found unless result

    expires_in 1.hour, public: true
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["Content-Security-Policy"] = "default-src 'none'"
    send_data result.body, type: result.type, disposition: "inline"
  end
end
