# frozen_string_literal: true

namespace :carnelian do
  namespace :sender_rules do
    desc "Apply DefaultSenderRules catalog (EMAIL=addr or ALL=1). Does not run on deploy."
    task seed: :environment do
      accounts =
        if ENV["ALL"].to_s == "1"
          EmailAccount.active.to_a
        elsif ENV["EMAIL"].present?
          [ EmailAccount.find_by!(email: ENV["EMAIL"]) ]
        else
          abort "Set EMAIL=user@example.com or ALL=1"
        end
      accounts.each do |account|
        n = Carnelian::DefaultSenderRules.apply!(account)
        puts "seeded #{n} rules for #{account.email}"
      end
    end
  end
end
