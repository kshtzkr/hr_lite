class AddBatchToHrLiteAwards < ActiveRecord::Migration[8.1]
  # The Send that announced the award. Awards given before batches have none.
  def change
    add_reference :hr_lite_awards, :batch, foreign_key: { to_table: :hr_lite_award_batches }
  end
end
