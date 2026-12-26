module HrLite
  module Admin
    class PayrollRunsController < SuperadminController
      # Approvers (HR) read runs and approve them without running payroll.
      skip_before_action :require_money_access!, only: %i[index show approve]
      before_action :require_approver_or_money!, only: %i[index show approve]
      # The register carries every bank account: its own key, not just payroll.manage.
      before_action -> { hr_require_permission!("payroll.export", scope: :all) }, only: :register
      def index
        @runs = paginate(PayrollRun.recent_first)
      end

      def new
        @run = PayrollRun.new(period_month: Date.current.prev_month.beginning_of_month)
      end

      def create
        month = parse_month_param(params.dig(:payroll_run, :period_month))
        @run = PayrollRun.new(period_month: month, created_by_id: hr_current_user.id,
                              notes: params.dig(:payroll_run, :notes))
        if PayrollRun.transaction { @run.save && audit!("payroll.created", @run) }
          redirect_to admin_payroll_run_path(@run), notice: "Run created — compute when ready."
        else
          render :new, status: :unprocessable_entity
        end
      end

      def show
        @run = PayrollRun.find(params[:id])
        @slips = @run.salary_slips.includes(:user).sort_by { |slip| HrLite.display_name(slip.user) }
        @skipped = @run.review? ? EmployeeProfile.active_for(@run.period_month).where.not(user_id: @slips.map(&:user_id)).includes(:user) : []
      end

      def destroy
        run = PayrollRun.find(params[:id])
        if PayrollRun.transaction { run.destroy && audit!("payroll.deleted", run) }
          redirect_to admin_payroll_runs_path, notice: "Draft run deleted.", status: :see_other
        else
          redirect_to admin_payroll_run_path(run), alert: run.errors.full_messages.to_sentence,
                      status: :see_other
        end
      end

      def compute
        transition { |run| run.compute_later!(actor: hr_current_user) && "Compute started." }
      end

      def approve
        transition { |run| run.approve!(actor: hr_current_user) && (run.published? ? "Approved — run finalized and published." : "Approved — one more approver publishes it.") }
      end

      def unlock
        transition { |run| run.unlock!(actor: hr_current_user) && "Back in review." }
      end

      def publish
        day = HrLite.config.slip_release_day
        opens = day && "Published — employees can open it, and are notified, from the #{day.ordinalize} of next month."
        transition { |run| run.publish!(actor: hr_current_user) && (opens || "Published — employees notified.") }
      end

      # Payout register: the full money sheet including bank details —
      # deliberately leadership-only PII.
      def register
        run = PayrollRun.find(params[:id])
        csv = register_csv(run)
        # A GET that walks out of the building with every employee's pay and
        # bank account. Nothing else in the module leaks this much in one
        # click, so the download itself is the auditable event.
        AuditLog.record!(
          action: "payroll.register_exported", subject: run, actor: hr_current_user,
          changes: { "period" => run.label, "rows" => run.salary_slips.count,
                     "includes_bank_details" => true }
        )
        send_data csv, filename: "payroll-register-#{run.period_month.strftime('%Y-%m')}.csv",
                       type: "text/csv"
      end

      private

      def audit!(action, run) = AuditLog.record!(action: action, subject: run, actor: hr_current_user, changes: { "period" => run.label })

      def require_approver_or_money!
        return if hr_can?("payroll.manage", scope: :all)

        hr_require_permission!("payroll.approve", scope: :all)
      end

      def transition
        run = PayrollRun.find(params[:id])
        notice = yield(run)
        redirect_to admin_payroll_run_path(run), notice: notice
      rescue ActiveRecord::RecordInvalid => e
        alert = e.message.match?(/approver|recompute/) ? e.message.sub(/\AValidation failed: /, "").capitalize + "." : "That step is not available from #{run.status}."
        redirect_to admin_payroll_run_path(run), alert: alert
      end

      def register_csv(run)
        require "csv"
        # A cell opening with = + - @ runs as a formula; names are staff-typed.
        safe = ->(v) { v.is_a?(String) && v.match?(/\A[=+\-@\t\r]/) ? "'#{v}" : v }
        CSV.generate do |csv|
          csv << [ "Code", "Name", "Days", "LOP", "Gross", "PF", "ESI", "PT", "TDS",
                   "Net pay", "Bank", "Account", "IFSC" ]
          slips = run.salary_slips.includes(:user).to_a
          profiles = EmployeeProfile.where(user_id: slips.map(&:user_id)).index_by(&:user_id) # one query, not one a slip
          slips.each do |slip|
            profile = profiles[slip.user_id]
            deductions = slip.deductions_rows.index_by { |row| row["code"] }
            csv << [
              profile&.employee_code, HrLite.display_name(slip.user),
              slip.payable_days, slip.effective_lop_days,
              slip.gross_earnings, deductions.dig("pf_employee", "amount") || 0,
              deductions.dig("esi_employee", "amount") || 0, deductions.dig("pt", "amount") || 0,
              deductions.dig("tds", "amount") || 0, slip.net_pay,
              profile&.bank_name, profile&.bank_account_number, profile&.bank_ifsc
            ].map(&safe)
          end
        end
      end
    end
  end
end
