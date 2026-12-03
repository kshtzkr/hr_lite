class AddUnpaidDaysToHrLiteSalarySlips < ActiveRecord::Migration[8.1]
  # The days payroll ticked as unpaid on the slip's calendar: { "2026-11-03" => "1", "2026-11-04" => "0.5" }.
  # NULL follows attendance.
  def change
    add_column :hr_lite_salary_slips, :unpaid_days, :json
  end
end
