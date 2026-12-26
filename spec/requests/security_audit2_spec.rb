require "rails_helper"

# Second security pass (2026-10-16): self-edits, expiring file links and the
# audit trail. Each example is the refusal, the redaction or the row.
RSpec.describe "Security audit 2", type: :request do
  let(:hr) { user_with_roles(HrLite::Role::HR, name: "Chitra") }
  let(:employee) { user_with_roles(HrLite::Role::EMPLOYEE, name: "Meera") }
  let(:boss) { user_with_roles(HrLite::Role::SUPER_ADMIN, name: "Owner") }

  def pdf = { io: StringIO.new("%PDF-1.4\n%fake\n"), filename: "scan.pdf", content_type: "application/pdf" }
  def actions = HrLite::AuditLog.pluck(:action)

  it "404s HR editing, re-paying or offboarding their own profile (SE-1)" do
    own = create(:employee_profile, user: hr, permanent_wfh: false)
    sign_in hr

    patch "/hr/admin/employees/#{own.id}", params: { employee_profile: { permanent_wfh: "1" } }
    expect(response).to have_http_status(:not_found)
    get "/hr/admin/employees/#{own.id}/salary_structures/new"
    expect(response).to have_http_status(:not_found)
    post "/hr/admin/employees/#{own.id}/offboard"
    expect(response).to have_http_status(:not_found)
    expect(own.reload).to have_attributes(permanent_wfh: false, date_of_exit: nil)
  end

  it "lets Super Admin edit their own record, and audits it (SE-1, owner decision 2026-10-17)" do
    own = create(:employee_profile, user: boss, permanent_wfh: false)
    sign_in boss

    patch "/hr/admin/employees/#{own.id}", params: { employee_profile: { permanent_wfh: "1" } }
    expect(own.reload.permanent_wfh).to be(true)
    expect(HrLite::AuditLog.where(subject: own, action: "update", actor: boss)).to exist
    get "/hr/admin/employees/#{own.id}/salary_structures/new"
    expect(response).to have_http_status(:ok)
  end

  describe "your own pay" do
    let(:finance) { user_with_roles(HrLite::Role::FINANCE, name: "Farah") }
    let(:bonus) { HrLite::SalaryComponent.find_by!(code: "bonus") }

    around { |example| travel_to(Date.new(2027, 7, 5)) { example.run } }

    before { HrLite::SalaryComponent.seed_defaults! }

    def override_slip_of(user, as:)
      create(:employee_profile, user: user)
      create(:salary_structure, user: user)
      run = HrLite::PayrollRun.first || create(:payroll_run, period_month: Date.new(2027, 6, 1))
      run.compute!(actor: boss)
      slip = run.salary_slips.find_by!(user_id: user.id)
      sign_in as
      patch "/hr/admin/salary_slips/#{slip.id}", params: { salary_slip: { lop_override: "0" } }
      slip.reload.lop_override
    end

    def add_bonus(user, as:)
      sign_in as
      post "/hr/admin/payroll_line_items", params: { payroll_line_item: {
        user_id: user.id, component_id: bonus.id, period_month: "2027-06", amount: "5000"
      } }
      HrLite::PayrollLineItem.where(user_id: user.id).count
    end

    it "404s HR and Finance overriding their own slip" do
      expect(override_slip_of(hr, as: hr)).to be_nil
      expect(response).to have_http_status(:not_found)
      expect(override_slip_of(finance, as: finance)).to be_nil
      expect(response).to have_http_status(:not_found)
    end

    it "404s Finance on its own salary structure" do
      own = create(:employee_profile, user: finance)
      sign_in finance
      get "/hr/admin/employees/#{own.id}/salary_structures/new"
      expect(response).to have_http_status(:not_found)
    end

    it "404s Finance adding a one-off item for itself" do
      expect(add_bonus(finance, as: finance)).to eq(0)
      expect(response).to have_http_status(:not_found)
    end

    it "404s Finance removing its own one-off item" do
      item = HrLite::PayrollLineItem.create!(user_id: finance.id, component: bonus, period_month: Date.new(2027, 6, 1), amount: 5000, created_by_id: boss.id)
      sign_in finance
      delete "/hr/admin/payroll_line_items/#{item.id}"
      expect(response).to have_http_status(:not_found)
      expect(HrLite::PayrollLineItem.exists?(item.id)).to be(true)
    end

    it "404s Finance recording, closing or cancelling a loan on its own pay" do
      own = HrLite::Loan.create!(user_id: finance.id, principal: 60_000, monthly_instalment: 5_000, starts_on: Date.new(2027, 7, 1))
      sign_in finance

      post "/hr/admin/loans", params: { loan: { user_id: finance.id, principal: "9000", monthly_instalment: "3000", starts_on: "2027-08-01" } }
      expect(response).to have_http_status(:not_found)
      %w[close cancel].each do |step|
        post "/hr/admin/loans/#{own.id}/#{step}"
        expect(response).to have_http_status(:not_found)
      end
      expect([ HrLite::Loan.where(user_id: finance.id).count, own.reload.status ]).to eq([ 1, "active" ])

      post "/hr/admin/loans/#{HrLite::Loan.create!(user_id: employee.id, principal: 9_000, monthly_instalment: 3_000, starts_on: Date.new(2027, 7, 1)).id}/close"
      expect(response).to have_http_status(:found)
    end

    it "still lets Super Admin change their own, and Finance someone else's" do
      expect(override_slip_of(boss, as: boss)).to eq(0)
      expect(override_slip_of(employee, as: finance)).to eq(0)
      expect(add_bonus(boss, as: boss)).to eq(1)
      expect(add_bonus(employee, as: finance)).to eq(1)
      delete "/hr/admin/payroll_line_items/#{HrLite::PayrollLineItem.find_by!(user_id: employee.id).id}"
      expect(HrLite::PayrollLineItem.exists?(user_id: employee.id)).to be(false)
    end
  end

  describe "tax inputs on the profile form" do
    let(:lead) { user_with_roles(HrLite::Role::LEADERSHIP, name: "Lata") }
    let(:other) { create(:employee_profile, fy_opening_gross: 250_000) }
    let(:tax_inputs) { { tax_regime: "old", declared_annual_deductions: "150000", fy_opening_gross: "1", fy_opening_tds: "500000" } }

    it "are neither shown to nor taken from somebody without tax.manage" do
      sign_in lead

      get "/hr/admin/employees/#{other.id}/edit"
      expect(response.body).to include("employee_profile[bank_account_number]")
      expect(response.body).not_to include("tax_regime", "declared_annual_deductions", "fy_opening_gross", "fy_opening_tds", "250000")

      patch "/hr/admin/employees/#{other.id}", params: { employee_profile: tax_inputs.merge(designation: "Lead") }
      expect(other.reload).to have_attributes(designation: "Lead", tax_regime: "new", declared_annual_deductions: nil,
                                              fy_opening_gross: 250_000, fy_opening_tds: nil)
    end

    it "are left at their defaults when Leadership onboards somebody" do
      joiner = create(:user)
      sign_in lead

      post "/hr/admin/employees", params: { employee_profile: tax_inputs.merge(user_id: joiner.id, date_of_joining: "2027-01-04") }

      expect(HrLite::EmployeeProfile.find_by!(user_id: joiner.id)).to have_attributes(tax_regime: "new", fy_opening_gross: nil, fy_opening_tds: nil)
    end

    it "stay with HR, who verifies tax" do
      sign_in hr

      get "/hr/admin/employees/#{other.id}/edit"
      expect(response.body).to include("employee_profile[tax_regime]", "employee_profile[fy_opening_tds]", "250000")

      patch "/hr/admin/employees/#{other.id}", params: { employee_profile: tax_inputs }
      expect(other.reload).to have_attributes(tax_regime: "old", declared_annual_deductions: 150_000, fy_opening_gross: 1, fy_opening_tds: 500_000)
    end
  end

  describe "an admin's record, and your own" do
    let(:lead) { user_with_roles(HrLite::Role::LEADERSHIP, name: "Lata") }
    let(:finance) { user_with_roles(HrLite::Role::FINANCE, name: "Farah") }

    before { HrLite.config.offboard_user = ->(_user) { } }

    it "404s HR offboarding an admin, who keeps the role" do
      owner_profile = create(:employee_profile, user: boss)
      sign_in hr

      post "/hr/admin/employees/#{owner_profile.id}/offboard"

      expect(response).to have_http_status(:not_found)
      expect(owner_profile.reload.date_of_exit).to be_nil
      expect(HrLite.users_holding("role.manage", scope: :all)).to include(boss)

      post "/hr/admin/employees/#{create(:employee_profile, user: employee).id}/offboard"
      expect(response).to have_http_status(:found)
    end

    it "404s somebody holding HR and Finance editing their own profile" do
      both = user_with_roles(HrLite::Role::HR, HrLite::Role::FINANCE, name: "Both")
      own = create(:employee_profile, user: both, permanent_wfh: false)
      sign_in both

      patch "/hr/admin/employees/#{own.id}", params: { employee_profile: { permanent_wfh: "1" } }

      expect(response).to have_http_status(:not_found)
      expect(own.reload.permanent_wfh).to be(false)
    end

    it "404s Leadership accepting its own resignation" do
      create(:employee_profile, user: lead)
      resignation = HrLite::Resignation.create!(user_id: lead.id, reason: "moving", proposed_last_day: Date.current + 30)
      sign_in lead

      post "/hr/admin/resignations/#{resignation.id}/accept"

      expect(response).to have_http_status(:not_found)
      expect(resignation.reload.status).to eq("pending")
    end

    it "404s HR resolving the accountant's flag on its own payslip, not on somebody else's" do
      run = create(:payroll_run)
      own, other = [ hr, employee ].map { |user| HrLite::CaReview.flag!(create(:salary_slip, payroll_run: run, user: user), actor: boss, note: "TDS looks low") }
      sign_in hr

      post "/hr/admin/ca_reviews/#{own.id}/resolve", params: { note: "fine" }
      expect(response).to have_http_status(:not_found)
      post "/hr/admin/ca_reviews/#{other.id}/resolve", params: { note: "checked" }

      expect([ own.reload.status, other.reload.status ]).to eq(%w[flagged resolved])
    end

    it "404s Finance promoting, appraising or putting itself on a PIP" do
      own = create(:employee_profile, user: finance, designation: "Analyst")
      plan = HrLite::PerformancePlan.create!(user_id: finance.id, created_by_id: boss.id, start_date: Date.current, end_date: Date.current + 30, goals: "x")
      sign_in finance

      post "/hr/admin/employees/#{own.id}/designation_changes", params: { designation_change: { to_designation: "Director", effective_date: Date.current.to_s } }
      expect(response).to have_http_status(:not_found)
      get "/hr/admin/employees/#{own.id}/appraisals/new"
      expect(response).to have_http_status(:not_found)
      post "/hr/admin/performance_plans", params: { performance_plan: { user_id: finance.id, start_date: Date.current.to_s, end_date: (Date.current + 30).to_s, goals: "x" } }
      expect(response).to have_http_status(:not_found)
      patch "/hr/admin/performance_plans/#{plan.id}", params: { performance_plan: { status: "passed" } }
      expect(response).to have_http_status(:not_found)

      expect([ own.reload.designation, plan.reload.status, HrLite::PerformancePlan.where(user_id: finance.id).count ]).to eq([ "Analyst", "active", 1 ])
    end
  end

  it "audits a change to a role's grants, and only a change (SE-4)" do
    role = HrLite::Role.create!(name: "Auditors")
    role.replace_grants!("audit.view" => "all")
    role.replace_grants!("audit.view" => "team", "leave.view" => "self")
    expect(HrLite::AuditLog.where(action: "role.grants_changed").last.audited_changes)
      .to eq("audit.view" => %w[all team], "leave.view" => [ nil, "self" ])

    expect { role.replace_grants!("audit.view" => "team", "leave.view" => "self") }.not_to change(HrLite::AuditLog, :count)
  end

  it "hands HR a tax-proof link that dies after five minutes (SE-5)" do
    declaration = HrLite::TaxDeclaration.create!(user_id: employee.id, regime: "old",
                                                 financial_year: HrLite::FinancialYear.start_for(Date.current))
    item = declaration.tax_declaration_items.create!(section: "80c", declared_amount: BigDecimal("150000"))
    item.proofs.attach(pdf)
    sign_in hr

    get "/hr/admin/tax_declarations/#{declaration.id}/proofs/#{item.proofs.sole.id}"
    link = response.location
    travel(6.minutes) { get link }
    expect(response).to have_http_status(:not_found)
  end

  it "serves the ID-card photo on a link that expires (SE-6)" do
    profile = create(:employee_profile, user: employee)
    profile.photo.attach(io: StringIO.new("\x89PNG\r\n\x1A\n".b), filename: "me.png", content_type: "image/png")
    sign_in employee

    get "/hr/id_card"
    src = response.body[%r{/rails/active_storage/blobs/proxy/[^"]+}]
    travel(2.hours) { get src }
    expect(response).to have_http_status(:not_found)
  end

  it "keeps a date of birth and help-desk text out of the audit trail (SE-10)" do
    profile = create(:employee_profile, user: employee)
    profile.update!(date_of_birth: Date.new(1990, 4, 12))
    request = HrLite::HrRequest.create!(user: employee, category: "bank_change", subject: "New account at HDFC", body: "Account 99887766")

    trail = HrLite::AuditLog.where(subject_id: [ profile.id, request.id ]).pluck(:audited_changes)
    expect(trail.to_s).not_to include("1990", "HDFC", "99887766")
    expect(trail.to_s).to include("[changed]")
  end

  it "files an 'Aadhaar' or ' PAN ' upload in the money tier, whatever the case (SE-13)" do
    docs = [ "Aadhaar", " PAN " ].map { |category| HrLite::Document.create!(user_id: employee.id, category: category, title: "ID", file: pdf) }
    expect(docs.map(&:visibility)).to eq(%w[money money])
  end

  it "mentions employees in kudos, never an outside login (SE-14)" do
    ca = user_with_roles(HrLite::Role::CA, name: "Outside CA")
    kudo = create(:kudo, giver: hr, message: "Thanks @[Meera](#{employee.id}) @[CA](#{ca.id})")

    expect(kudo.register_mentions!).to eq([ employee ])
  end

  it "takes away everything but the Employee role on offboarding (SE-15)" do
    leaver = user_with_roles(HrLite::Role::EMPLOYEE, HrLite::Role::FINANCE, name: "Leaver")
    profile = create(:employee_profile, user: leaver)
    sign_in hr

    post "/hr/admin/employees/#{profile.id}/offboard"
    expect(HrLite::RoleAssignment.for_user(leaver).map { |a| a.role.name }).to eq([ HrLite::Role::EMPLOYEE ])
  end

  it "audits comp-off credits, resignations and payroll runs being created or deleted (SE-18)" do
    create(:leave_type, :comp_off, code: "CO", name: "Comp off")
    create(:comp_off_request, user: employee).approve!(actor: hr)

    HrLite::Resignation.create!(user: employee, proposed_last_day: Date.current + 30).withdraw!(actor: employee)
    HrLite::Resignation.create!(user: employee, proposed_last_day: Date.current + 30).accept!(actor: hr)

    sign_in boss
    post "/hr/admin/payroll_runs", params: { payroll_run: { period_month: Date.current.prev_month.strftime("%Y-%m") } }
    delete "/hr/admin/payroll_runs/#{HrLite::PayrollRun.last.id}"

    expect(actions).to include("comp_off.approved", "resignation.submitted", "resignation.withdrawn",
                               "resignation.accepted", "payroll.created", "payroll.deleted")
  end
end
