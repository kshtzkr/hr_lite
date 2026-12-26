require "rails_helper"

# Two real requests at once: separate threads, separate connections, both
# copies loaded before either acts. sqlite drops FOR UPDATE, so this group runs
# only when DATABASE_URL points at PostgreSQL (CONTRIBUTING.md) and writes for
# real: give it an empty database.
RSpec.describe "Two requests at once", :postgres, no_legacy_bridge: true do
  self.use_transactional_tests = false

  def owner = @owner ||= user_with_roles(HrLite::Role::SUPER_ADMIN, name: "Asha")

  before { HrLite.config.notify = ->(**) { } }
  after { wipe! }

  # Everything but the migrations' seeds that specs read: roles, their grants and the
  # hiring template. Their 14 audit rows go too; run ids restart, so old rows would be miscounted.
  def wipe!
    @owner = nil
    HrLite::Current.reset
    connection = ActiveRecord::Base.connection
    seeded = %w[schema_migrations ar_internal_metadata hr_lite_roles hr_lite_role_grants hr_lite_hiring_templates]
    tables = (connection.tables - seeded).map { |table| connection.quote_table_name(table) }
    connection.execute("TRUNCATE #{tables.join(', ')} RESTART IDENTITY CASCADE")
  end

  def race(*steps)
    gate = Queue.new
    threads = steps.map do |step|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          gate.pop
          step.call
        rescue => e
          e
        end
      end
    end
    sleep 0.05 # both threads parked on the gate
    steps.size.times { gate << :go }
    threads.map(&:value)
  end

  def employee = create(:employee_profile).user.tap { |user| create(:salary_structure, user: user) }
  def copies(record) = Array.new(2) { record.class.find(record.id) }
  def actions(run) = HrLite::AuditLog.where(subject: run).order(:id).pluck(:action)

  def computed_run
    employee
    create(:payroll_run).tap { |run| run.compute!(actor: owner) }
  end

  def each_round(times = 25)
    Array.new(times) { yield.tap { wipe! } }.uniq
  end

  describe "payroll" do
    it "publishes a run once when two approvals arrive together" do
      outcomes = each_round do
        run = computed_run
        first, second = copies(run)
        refused = race(-> { first.approve!(actor: owner) }, -> { second.approve!(actor: owner) }).grep(Exception).size
        [ run.reload.status, actions(run).count("payroll.published"), refused ]
      end

      expect(outcomes).to eq([ [ "published", 1, 1 ] ])
    end

    it "never recomputes a run that an approval has just published" do
      outcomes = each_round do
        run = computed_run
        approval, compute = copies(run)
        race(-> { approval.approve!(actor: owner) }, -> { compute.compute!(actor: owner) })
        actions(run).drop_while { |action| action != "payroll.published" }.drop(1)
      end

      expect(outcomes).to eq([ [] ])
    end

    it "either unlocks or publishes a finalized run, and keeps the loan instalment when it publishes" do
      outcomes = each_round do
        run = computed_run
        HrLite::Loan.create!(user_id: run.salary_slips.first.user_id, principal: 60_000, monthly_instalment: 5_000, starts_on: run.period_month)
        run.compute!(actor: owner)
        run.finalize!(actor: owner)
        unlock, publish = copies(run)
        race(-> { unlock.unlock!(actor: owner) }, -> { publish.publish!(actor: owner) })
        [ run.reload.status, HrLite::LoanRepayment.count ]
      end

      expect(outcomes - [ [ "review", 0 ], [ "published", 1 ] ]).to be_empty
    end

    it "books a loan instalment once under two approvals" do
      run = computed_run
      HrLite::Loan.create!(user_id: run.salary_slips.first.user_id, principal: 60_000, monthly_instalment: 5_000, starts_on: run.period_month)
      run.compute!(actor: owner)
      first, second = copies(run)

      race(-> { first.approve!(actor: owner) }, -> { second.approve!(actor: owner) })

      expect(HrLite::LoanRepayment.count).to eq(1)
    end

    it "creates one run when the same month is created twice" do
      month = Date.current.prev_month.beginning_of_month

      results = race(-> { HrLite::PayrollRun.create!(period_month: month) }, -> { HrLite::PayrollRun.create!(period_month: month) })

      expect([ HrLite::PayrollRun.where(period_month: month).count, results.grep(Exception).size ]).to eq([ 1, 1 ])
    end

    it "leaves one payslip a person when a draft is computed twice at once" do
      employee
      run = create(:payroll_run)
      first, second = copies(run)

      race(-> { first.compute!(actor: owner) }, -> { second.compute!(actor: owner) })

      expect([ run.reload.status, HrLite::SalarySlip.where(payroll_run_id: run.id).count ]).to eq([ "review", 1 ])
    end
  end

  describe "attendance and leave" do
    it "keeps one day and one check-in when two punches arrive together" do
      user = create(:employee_profile).user

      results = race(-> { HrLite::AttendancePuncher.call(user: user, kind: :check_in) }, -> { HrLite::AttendancePuncher.call(user: user, kind: :check_in) })

      expect(results.grep(Exception)).to be_empty
      expect([ HrLite::AttendanceRecord.where(user_id: user.id).count, HrLite::AttendancePunch.where(user_id: user.id, kind: "in").count,
               results.count(&:ok?) ]).to eq([ 1, 1, 1 ])
    end

    it "spends a one-day balance once when two leave requests are approved together" do
      user = create(:employee_profile).user
      type = create(:leave_type, annual_quota: 1)
      tuesday = Date.current.next_month.change(day: 10).next_occurring(:tuesday)
      requests = [ tuesday, tuesday + 1 ].map { |day| create(:leave_request, user: user, leave_type: type, start_date: day, end_date: day) }
      first, second = requests.map { |request| HrLite::LeaveRequest.find(request.id) }

      race(-> { first.approve!(actor: owner) }, -> { second.approve!(actor: owner) })

      expect(requests.map { |request| request.reload.status }).to eq(%w[approved approved])
      expect(requests.map { |request| request.reload.paid_days }).to contain_exactly(nil, 0) # the second is loss of pay
      expect(HrLite::LeaveBalance.for(user, type, tuesday.year).available(as_of: tuesday)).to eq(0)
    end
  end
end
