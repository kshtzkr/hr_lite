require "rails_helper"

# A run is approved only on the numbers it was computed from, and every
# transition is decided on the row as it is now.
RSpec.describe "Payroll integrity", no_legacy_bridge: true do
  let(:owner) { user_with_roles(HrLite::Role::SUPER_ADMIN, name: "Asha") }
  let(:hr) { user_with_roles(HrLite::Role::HR, name: "Chitra") }
  let(:june) { Date.new(2027, 6, 1) }
  let!(:employee) { create(:employee_profile).user.tap { |user| create(:salary_structure, user: user) } }

  around { |example| travel_to(Date.new(2027, 7, 5)) { example.run } }

  def computed_run = HrLite::PayrollRun.create!(period_month: june).tap { |run| run.compute!(actor: owner) }

  def claim_on(month)
    category = HrLite::ExpenseCategory.find_or_create_by!(name: "Travel") { |c| c.receipt_required = false }
    HrLite::Expense.create!(user_id: employee.id, category: category, amount: 1_200, status: "approved",
                            spent_on: Date.new(2027, 6, 10), description: "Cab")
                   .tap { |claim| claim.reimburse!(actor: owner, period_month: month) }
  end

  def claims_paid(run) = run.salary_slips.find_by!(user_id: employee.id).earnings_rows.count { |row| row["code"] == "reimbursement" }

  describe "a claim booked after compute" do
    it "is not marked reimbursed by a run that never paid it" do
      run = computed_run
      claim = claim_on(june)

      expect { run.reload.approve!(actor: owner) }.to raise_error(ActiveRecord::RecordInvalid, /recompute/)
      expect([ run.reload.status, claim.reload.status ]).to eq(%w[review approved])

      run.compute!(actor: owner)
      run.approve!(actor: owner)
      expect([ claims_paid(run), claim.reload.status ]).to eq([ 1, "reimbursed" ])
    end

    it "is not given a first approval either" do
      run = computed_run
      claim_on(june)

      expect { run.reload.approve!(actor: hr) }.to raise_error(ActiveRecord::RecordInvalid, /recompute/)
      expect(run.reload.first_approved_by_id).to be_nil
    end

    it "is not paid by two months when it is moved to the next one" do
      claim = claim_on(june)
      run = computed_run
      claim.reimburse!(actor: owner, period_month: june.next_month)

      expect { run.reload.approve!(actor: owner) }.to raise_error(ActiveRecord::RecordInvalid, /recompute/)
      run.compute!(actor: owner)
      expect(claims_paid(run)).to eq(0)
    end
  end

  describe "an input that changed after compute and flagged nothing" do
    def revise_salary = create(:salary_structure, user: employee, effective_from: june, basic: 60_000, hra: 30_000, special_allowance: 20_000)

    it "refuses approval after HR fixes a day's attendance, names it on the run, and approves once recomputed" do
      run = computed_run
      day = Date.new(2027, 6, 14)
      HrLite::AttendanceRecord.create!(user_id: employee.id, date: day, check_in_at: day.in_time_zone.change(hour: 9),
                                       check_out_at: day.in_time_zone.change(hour: 18))

      expect { run.approve!(actor: owner) }.to raise_error(ActiveRecord::RecordInvalid, /recompute/)
      expect(run.reload).to have_attributes(status: "review", warnings: include(/changed after compute/))

      run.compute!(actor: owner)
      run.approve!(actor: owner)
      expect(run.reload).to be_published
    end

    it "refuses a first approval after a salary revision" do
      run = computed_run
      revise_salary

      expect { run.approve!(actor: hr) }.to raise_error(ActiveRecord::RecordInvalid, /recompute/)
      expect(run.reload.first_approved_by_id).to be_nil
    end

    it "is not auto-approved, and the run says why" do
      run = computed_run
      run.update!(warnings: []) # clean: the shipped card can be a year behind this spec's clock
      revise_salary

      expect(run.auto_approve!).to be(false)
      expect(run.reload).to have_attributes(status: "review", auto_approved_at: nil)
      expect(run.blocking_warnings).to include(/changed after compute/)
    end

    it "approves nothing when the check itself fails, and says why on the run" do
      run = computed_run
      run.update!(warnings: [])
      allow(HrLite::PayrollRunProcessor).to receive(:call).and_raise("boom")

      expect(run.auto_approve!).to be(false)
      expect(run.reload).to have_attributes(status: "review", auto_approved_at: nil)
      expect(run.blocking_warnings).to contain_exactly(/after compute failed \(boom\)/)
      expect { run.approve!(actor: owner) }.to raise_error(ActiveRecord::RecordInvalid, /recompute/)
    end

    it "leaves an untouched run's payslips exactly as computed" do
      run = computed_run
      computed = run.salary_slips.pluck(:id, :computed_at, :updated_at)

      run.approve!(actor: owner)

      expect(run.reload).to be_published
      expect(run.salary_slips.pluck(:id, :computed_at, :updated_at)).to eq(computed)
    end
  end

  describe "a request that read the run before it was published" do
    let(:run) { computed_run }
    let(:stale) { HrLite::PayrollRun.find(run.id) }
    let(:also_stale) { HrLite::PayrollRun.find(run.id) }

    before do
      stale && also_stale
      run.approve!(actor: owner)
    end

    it "cannot recompute it" do
      computed = run.salary_slips.pluck(:id, :computed_at)

      expect { stale.compute!(actor: owner) }.to raise_error(ActiveRecord::RecordInvalid)
      expect { also_stale.compute_later!(actor: owner) }.to raise_error(ActiveRecord::RecordInvalid)
      expect(run.reload.status).to eq("published")
      expect(run.salary_slips.pluck(:id, :computed_at)).to eq(computed)
    end

    it "cannot publish it a second time" do
      expect { stale.approve!(actor: owner) }.to raise_error(ActiveRecord::RecordInvalid)
      expect(HrLite::AuditLog.where(subject: run, action: "payroll.published").count).to eq(1)
    end
  end

  describe "the run page", type: :request do
    it "forgets the first approval when a slip is changed in review" do
      run = computed_run
      run.approve!(actor: hr)
      sign_in owner

      patch "/hr/admin/salary_slips/#{run.salary_slips.first.id}", params: { salary_slip: { lop_override: "1" } }

      expect(run.reload.first_approved_by_id).to be_nil
    end

    it "keeps every payslip when deleting a published run is refused" do
      run = computed_run
      run.approve!(actor: owner)
      sign_in owner

      delete "/hr/admin/payroll_runs/#{run.id}"

      expect([ run.reload.status, run.salary_slips.count ]).to eq([ "published", 1 ])
      expect { run.salary_slips.first.destroy }.to raise_error(ActiveRecord::ReadOnlyRecord)
    end

    it "says to recompute when the run changed after compute" do
      run = computed_run
      claim_on(june)
      sign_in owner

      post "/hr/admin/payroll_runs/#{run.id}/approve"
      follow_redirect!

      expect(response.body).to include("Recompute first")
      expect(run.reload.status).to eq("review")
    end
  end
end
