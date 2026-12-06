class CreateHrLiteAwardBatches < ActiveRecord::Migration[8.1]
  # One Send of award winners. The unique token is the one-time claim of a
  # previewed batch; the timestamps make it the outbox for its notifications.
  def change
    create_table :hr_lite_award_batches do |t|
      t.string :token, null: false
      t.datetime :claimed_until
      t.datetime :winners_notified_at
      t.datetime :team_notified_at

      t.timestamps
    end
    add_index :hr_lite_award_batches, :token, unique: true
  end
end
