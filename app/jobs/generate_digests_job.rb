# frozen_string_literal: true

class GenerateDigestsJob < ApplicationJob
  queue_as :default

  def perform
    Carnelian::DigestService.generate_all!
  end
end
