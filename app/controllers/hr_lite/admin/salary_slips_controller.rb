module HrLite
  module Admin
    class SalarySlipsController < SuperadminController
      # A CA reads a slip to verify it (payroll.view, all) without running payroll.
      skip_before_action :require_money_access!, only: %i[show update]
      # HR approves payroll, so HR may correct a slip in review as whoever runs payroll may.
      before_action -> { hr_can?("payroll.approve", scope: :all) || require_money_access! }, only: :update
      before_action -> { hr_require_permission!("payroll.view", scope: :all) }, only: :show

      def show
        @slip = SalarySlip.includes(:payroll_run).find(params[:id])
        @profile = @slip.user_profile
        respond_to do |format|
          format.html
          format.pdf { send_slip_pdf(@slip, fallback: admin_salary_slip_path(@slip), code: @profile&.employee_code) }
        end
      end

      # Review-stage overrides (LOP days / monthly TDS) — the slip rebuilds
      # immediately with the overrides applied.
      def update
        slip = SalarySlip.includes(:payroll_run).find(params[:id])
        refuse_own_pay!(slip.user_id)
        run = slip.payroll_run
        unless run.review?
          return redirect_to admin_salary_slip_path(slip),
                             alert: "Overrides are only editable while the run is in review."
        end

        # The calendar posts each day's choice (full day, first or second half); their sum is the unpaid count. Other forms leave both alone.
        ticked = params.dig(:salary_slip, :unpaid)
        unpaid = slip.unpaid_days
        lop_override = slip.lop_override&.to_s
        if ticked
          days = run.period_month.all_month.map(&:iso8601)
          unpaid = params[:reset] ? nil : ticked.to_unsafe_h.select { |date, value| days.include?(date) && %w[1 first second].include?(value) }
          lop_override = unpaid&.values&.sum { |value| value == "1" ? 1 : 0.5.to_d }&.to_s
        elsif params[:salary_slip]&.key?(:lop_override)
          unpaid = nil
          lop_override = params.dig(:salary_slip, :lop_override).presence
        end
        # The run table posts unpaid days alone: a TDS override it never showed stays.
        tds_override = params[:salary_slip]&.key?(:tds_override) ? params.dig(:salary_slip, :tds_override).presence : slip.tds_override&.to_s
        profile = EmployeeProfile.find_by(user_id: slip.user_id)
        structure = SalaryStructure.effective_for(slip.user, run.period_month)
        if structure.nil?
          return redirect_to admin_salary_slip_path(slip),
                             alert: "No salary structure is effective for #{run.label} — add one first."
        end

        lop = lop_override && BigDecimal(lop_override)
        tds = tds_override && BigDecimal(tds_override)
        # Unbounded overrides are a money bug, not a typo: a negative LOP pays
        # for days never worked, one above the month zeroes the person out.
        if lop && !lop.between?(0, slip.days_in_month)
          return redirect_to admin_salary_slip_path(slip),
                             alert: "LOP days must be between 0 and #{slip.days_in_month}."
        end
        if tds&.negative?
          return redirect_to admin_salary_slip_path(slip), alert: "TDS cannot be negative."
        end

        # Ticked boxes are the deductions to take; a post without them keeps the slip's own.
        deduct = params[:pay_full] ? [] : params.dig(:salary_slip, :deduct)
        skip = deduct ? SalarySlip::SKIPPABLE.keys - deduct : slip.skipped_deductions.split
        attributes = SlipBuilder.call(
          run: run, user: slip.user, structure: structure, profile: profile,
          lop_override: lop, tds_override: tds, skip: skip
        )
        slip.update!(attributes.merge(unpaid_days: unpaid))
        run.update!(first_approved_by_id: nil, first_approved_at: nil) # new numbers: the approval was of the old ones

        AuditLog.record!(
          action: "override", subject: slip, actor: hr_current_user,
          changes: { "period" => run.label, "employee" => HrLite.display_name(slip.user),
                     "lop_override" => lop_override || "cleared", "not_deducted" => skip.join(" ").presence || "none",
                     "tds_override" => tds_override ? "[changed]" : "cleared" }
        )
        redirect_to (ticked ? admin_payroll_run_path(run) : admin_salary_slip_path(slip)), notice: "Slip recomputed with overrides."
      rescue ArgumentError
        redirect_to admin_salary_slip_path(params[:id]), alert: "Overrides must be numbers."
      end
    end
  end
end
