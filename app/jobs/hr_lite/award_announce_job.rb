module HrLite
  # Relays one award batch's notifications from its outbox row. With no batch
  # it is the sweep: schedule it every 10 minutes on the host, so a batch whose
  # own job never ran (a crash between commit and enqueue) still goes out.
  class AwardAnnounceJob < ApplicationJob
    def perform(batch_id = nil)
      return AwardBatch.find_by(id: batch_id)&.announce if batch_id

      AwardBatch.stalled.find_each { |batch| self.class.perform_later(batch.id) }
    end
  end
end
