module HrLite
  # One Send of award winners, written in the same transaction as their award
  # rows. The unique token is the one-time claim of the previewed batch: a
  # replay or a second click loses on the index and creates nothing. The
  # stamps make the row the outbox for its notifications, so a crash after the
  # commit delays them (the sweep picks the batch up) but never loses them.
  class AwardBatch < ApplicationRecord
    LEASE = 10.minutes

    has_many :awards, foreign_key: :batch_id, inverse_of: :batch, dependent: :restrict_with_exception

    scope :unclaimed, -> { where(claimed_until: nil).or(where(claimed_until: ...Time.current)) }
    # Not fully told, nobody relaying it, and old enough that its own job should have run.
    scope :stalled, -> { unclaimed.where(team_notified_at: nil, created_at: ...LEASE.ago) }

    # Winners first, then the team. Each step is stamped once done, so a retry
    # never repeats one: a failed team notice never re-mails a winner. The
    # sends run outside any transaction; only the stamps are written.
    def announce
      return unless claim

      winners = awards.includes(:user).to_a
      unless winners_notified_at
        winners.each(&:notify_winner)
        update!(winners_notified_at: Time.current)
      end
      return if team_notified_at

      Award.announce(winners)
      update!(team_notified_at: Time.current)
    ensure
      update_columns(claimed_until: nil) if @claimed
    end

    private

    # One relay at a time. The lease is an atomic UPDATE, and a crashed run's
    # lease lapses, so the sweep can take the batch up again.
    def claim
      @claimed = self.class.unclaimed.where(id: id, team_notified_at: nil).update_all(claimed_until: LEASE.from_now) == 1
      reload if @claimed
      @claimed
    end
  end
end
