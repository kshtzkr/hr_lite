require "rails_helper"

RSpec.describe "Payroll without the detours", type: :request do
  let(:owner) { user_with_roles(HrLite::Role::SUPER_ADMIN) }
  let(:employee) { user_with_roles(HrLite::Role::EMPLOYEE, name: "Meera") }
  let(:profile) { create(:employee_profile, user: employee) }
  let(:run) { create(:payroll_run, period_month: Date.new(2027, 6, 1)).tap { |r| r.compute!(actor: owner) } }

  around { |example| travel_to(Date.new(2027, 7, 5)) { example.run } }

  before do
    HrLite::SalaryComponent.seed_defaults!
    create(:salary_structure, user: profile.user)
    sign_in owner
  end

  it "lets payroll download a slip's PDF before and after publishing, and nobody else" do
    slip = run.salary_slips.first
    allow(HrLite::PdfRenderer).to receive(:render) do |template:, assigns:, **|
      ActionController::Base.render(template: template, layout: "hr_lite/pdf", assigns: assigns)
    end
    get "/hr/admin/payroll_runs/#{run.id}"
    expect(response.body).to include(">Payslip</a>")
    get "/hr/admin/salary_slips/#{slip.id}"
    expect(response.body).to include("/hr/admin/salary_slips/#{slip.id}.pdf").and include("Draft. Not yet published")

    get "/hr/admin/salary_slips/#{slip.id}.pdf"
    expect(response.headers["Content-Disposition"]).to include("salary-slip-#{profile.employee_code}-2027-06.pdf")
    expect(response.body).to include("Draft. Not yet published to the employee.")

    key = slip.pdf_cache_key
    employee.touch(time: 1.minute.from_now) # a corrected name must not serve the cached draft
    expect(slip.reload.pdf_cache_key).not_to eq(key)

    run.finalize!(actor: owner)
    run.publish!(actor: owner)
    get "/hr/admin/salary_slips/#{slip.id}.pdf"
    expect(response.body).to include("Salary slip")
    expect(response.body).not_to include("Draft.")

    allow(HrLite::PdfRenderer).to receive(:render).and_return(nil)
    get "/hr/admin/salary_slips/#{slip.id}.pdf"
    expect(response).to redirect_to("/hr/admin/salary_slips/#{slip.id}")

    sign_in employee
    get "/hr/admin/salary_slips/#{slip.id}.pdf"
    expect(response).not_to have_http_status(:ok)
  end

  it "picks unpaid days on the slip's calendar, keeps the TDS override, and lets HR do it" do
    slip = run.salary_slips.first
    patch "/hr/admin/salary_slips/#{slip.id}", params: { salary_slip: { tds_override: "500" } }
    get "/hr/admin/payroll_runs/#{run.id}"
    expect(response.body).to include("/hr/admin/salary_slips/#{slip.id}#unpaid-days")
    get "/hr/admin/salary_slips/#{slip.id}"
    expect(response.body).to match(/name="salary_slip\[unpaid\]\[2027-06-01\]"[^>]*value="1"[^>]*checked/) # absent: full day unpaid

    sign_in user_with_roles(HrLite::Role::HR)
    patch "/hr/admin/salary_slips/#{slip.id}",
          params: { salary_slip: { unpaid: { "2027-06-01" => "1", "2027-06-02" => "first", "2027-06-04" => "", "2027-07-01" => "1", "2027-06-03" => "9" } } }
    expect(response).to redirect_to("/hr/admin/payroll_runs/#{run.id}")
    expect(slip.reload).to have_attributes(lop_override: 1.5, tds_override: 500, unpaid_days: { "2027-06-01" => "1", "2027-06-02" => "first" })

    patch "/hr/admin/salary_slips/#{slip.id}", params: { reset: "1", salary_slip: { unpaid: { "2027-06-01" => "1" } } }
    expect(slip.reload).to have_attributes(lop_override: nil, unpaid_days: nil)
  end

  it "lists whoever the run skipped with the fix, and says on a person's page why there is no slip" do
    bare = create(:employee_profile, user: user_with_roles(HrLite::Role::EMPLOYEE, name: "Dev"))
    get "/hr/admin/payroll_runs/#{run.id}"
    expect(response.body).to include("is not paid: no salary structure for June 2027",
                                     "/hr/admin/employees/#{bare.id}/salary_structures/new")
    get "/hr/admin/employees/#{bare.id}"
    expect(response.body).to include("add a salary structure first")
    get "/hr/admin/employees/#{profile.id}"
    expect(response.body).to include("June 2027", "/hr/admin/salary_slips/#{run.salary_slips.first.id}")
  end

  it "prices unpaid days of an earlier month into this month's pay item" do
    get "/hr/admin/payroll_runs/#{run.id}"
    expect(response.body).to include("/hr/admin/payroll_line_items/new?fix=1&amp;month=2027-06")
    post "/hr/admin/payroll_line_items", params: { days: "2", days_month: "2027-05", payroll_line_item: {
      user_id: employee.id, component_id: HrLite::SalaryComponent.find_by!(code: "arrears").id, period_month: "2027-06", amount: ""
    } }
    # 75,000 gross ÷ 31 days of May × 2
    expect(HrLite::PayrollLineItem.last).to have_attributes(amount: BigDecimal("4838.71"), note: "2 unpaid days of May 2027")
  end
end
