class MakeHrLiteAwardsUniquePerWinner < ActiveRecord::Migration[8.1]
  # A period may have several winners, but a person holds one award per kind
  # and period, whatever it is called. The old one-per-period rule means every
  # existing row already fits the new index.
  def up
    remove_index :hr_lite_awards, %i[kind period_start]
    add_index :hr_lite_awards, %i[user_id kind period_start], unique: true, name: "index_hr_lite_awards_one_per_winner"
  end

  def down
    remove_index :hr_lite_awards, name: "index_hr_lite_awards_one_per_winner"
    add_index :hr_lite_awards, %i[kind period_start], unique: true
  end
end
