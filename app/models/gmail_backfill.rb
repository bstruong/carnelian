# frozen_string_literal: true

class GmailBackfill < ApplicationRecord
  belongs_to :email_account

  STATUS_QUEUED = "queued"
  STATUS_RUNNING = "running"
  STATUS_COMPLETED = "completed"
  STATUS_FAILED = "failed"
  STATUSES = [ STATUS_QUEUED, STATUS_RUNNING, STATUS_COMPLETED, STATUS_FAILED ].freeze

  validates :start_on, presence: true
  validates :status, presence: true, inclusion: { in: STATUSES }
  validate :end_on_not_before_start_on

  STALE_AFTER = 2.hours

  scope :recent, -> { order(created_at: :desc) }
  scope :in_progress, -> { where(status: [ STATUS_QUEUED, STATUS_RUNNING ]) }

  def in_progress?
    status.in?([ STATUS_QUEUED, STATUS_RUNNING ])
  end

  # Mark abandoned queued/running rows failed so a new backfill can start.
  def self.expire_stale!(older_than: STALE_AFTER)
    cutoff = Time.current - older_than
    in_progress.find_each do |backfill|
      anchor = backfill.updated_at || backfill.started_at || backfill.created_at
      next if anchor.present? && anchor > cutoff

      backfill.mark_failed!("Backfill timed out (no progress for #{older_than.inspect})")
    end
  end

  def mark_queued!
    update!(status: STATUS_QUEUED, last_error: nil, finished_at: nil)
  end

  def mark_started!
    update!(status: STATUS_RUNNING, started_at: started_at || Time.current, last_error: nil)
  end

  def mark_completed!
    update!(status: STATUS_COMPLETED, finished_at: Time.current, page_token: nil, last_error: nil)
  end

  def mark_failed!(error)
    message =
      case error
      when String then error
      when Exception then error.message.to_s
      else error.to_s
      end
    update!(
      status: STATUS_FAILED,
      last_error: message.truncate(2_000),
      finished_at: Time.current
    )
  end

  def gmail_query
    Carnelian::GmailBackfillService.gmail_query(start_on: start_on, end_on: end_on)
  end

  def summary_line
    "fetched=#{fetched_count} new=#{new_count} skipped=#{skipped_count} " \
      "triaged=#{triaged_count} errors=#{error_count}"
  end

  private

  def end_on_not_before_start_on
    return if end_on.blank? || start_on.blank?
    return if end_on >= start_on

    errors.add(:end_on, "must be on or after start date")
  end
end
