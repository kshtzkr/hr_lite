class AddSkippedDeductionsToHrLiteSalarySlips < ActiveRecord::Migration[8.1]
  # Deductions payroll chose not to take from this person this month, as
  # space-separated SalarySlip::SKIPPABLE codes.
  def change
    add_column :hr_lite_salary_slips, :skipped_deductions, :string, null: false, default: ""
  end
end
