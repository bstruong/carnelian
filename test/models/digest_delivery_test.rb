# frozen_string_literal: true

require "test_helper"

class DigestDeliveryTest < ActiveSupport::TestCase
  setup do
    @account = EmailAccount.create!(name: "Digest Model", email: "digest_model@example.com")
  end

  test "item_ids_data tracks message ids and count" do
    delivery = @account.digest_deliveries.create!(
      period: "daily",
      generated_at: Time.current,
      status: "ready",
      item_ids_data: [ 1, 2, 3 ]
    )

    assert_equal [ 1, 2, 3 ], delivery.item_ids_data
    assert_equal 3, delivery.item_count
  end
end
