class AddNameToHrLiteAwards < ActiveRecord::Migration[8.1]
  # "Rockstar" of the month. Every award given so far was "Employee".
  def change
    add_column :hr_lite_awards, :name, :string, null: false, default: "Employee"
  end
end
