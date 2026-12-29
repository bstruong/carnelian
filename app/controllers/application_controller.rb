class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  helper_method :nav_accounts, :nav_pending_counts, :nav_pending_total, :nav_process_count

  private

  # Sidebar data, loaded lazily so non-HTML responses don't pay for it.
  def nav_accounts
    @nav_accounts ||= EmailAccount.active.order(:id).to_a
  end

  # { account_id => pending count } in a single grouped query (avoids N+1 in the sidebar).
  def nav_pending_counts
    @nav_pending_counts ||= begin
      counts = TriageRecord.processing_queue.unscope(:order).group(:email_account_id).count
      personal_ids = nav_accounts.select(&:personal_inbox?).map(&:id)
      if personal_ids.any?
        inbox = TriageRecord.gmail_inbox.unscope(:order).where(email_account_id: personal_ids)
          .group(:email_account_id).count
        personal_ids.each { |id| counts[id] = inbox.fetch(id, 0) }
      end
      counts
    end
  end

  def nav_pending_total
    nav_accounts.sum { |account| nav_pending_counts.fetch(account.id, 0) }
  end

  def nav_process_count
    nav_pending_total
  end
end
