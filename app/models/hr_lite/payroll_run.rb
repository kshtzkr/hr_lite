module HrLite
  # Monthly run lifecycle: draft -> processing -> review -> finalized ->
  # published (terminal). The page computes through PayrollComputeJob
  # (compute_later!); compute! itself is synchronous.
  class PayrollRun < ApplicationRecord
    STATUSES = %w[draft processing review finalized published].freeze

    has_many :salary_slips, dependent: :destroy
    belongs_to :created_by, class_name: HrLite.config.user_class, optional: true
    belongs_to :finalized_by, class_name: HrLite.config.user_class, optional: true
    belongs_to :published_by, class_name: HrLite.config.user_class, optional: true
    belongs_to :first_approved_by, class_name: HrLite.config.user_class, optional: true

    # A run with one of these is not paid on the 3rd without a person looking:
    # someone missing, a state levying ₹0, last year's / unverified rates, or
    # a change after compute ("… after compute — recompute") the slips lack.
    BLOCKING_WARNING = /\ANo (salary structure|professional-tax slabs)|statutory card|after compute/

    validates :period_month, presence: true, uniqueness: true
    validates :status, inclusion: { in: STATUSES }
    validate :period_is_first_of_month
    # Create-only: an existing run must stay transitionable forever.
    validate :period_is_a_closed_month, on: :create
    # prepend: `dependent: :destroy` above would otherwise delete the slips before this refuses.
    before_destroy :draft_only_destroy, prepend: true

    scope :recent_first, -> { order(period_month: :desc) }

    STATUSES.each { |s| define_method("#{s}?") { status == s } }

    def editable?
      draft? || processing? || review?
    end

    def label
      period_month.strftime("%B %Y")
    end

    # `processing` is allowed back in so a run stranded there by a killed
    # process (deploy roll, timeout) can be recomputed instead of blocking
    # that month forever.
    def compute!(actor:, from: nil)
      previous = transaction do
        raise_unless %w[draft review processing]
        (from || status).tap { update!(status: "processing") }
      end

      begin
        PayrollRunProcessor.call(self)
        transaction do
          # New numbers: an approval of the old ones no longer counts.
          update!(status: "review", processed_at: Time.current, first_approved_by_id: nil, first_approved_at: nil)
          audit!("payroll.computed", actor,
                 "slips" => salary_slips.count, "warnings" => warnings.length,
                 "from_status" => previous)
        end
        true
      rescue => e
        # Restore what the run WAS. Hardcoding "draft" here used to demote a
        # finalized or published run — which then exposed the delete-draft
        # control, and that cascades over every salary slip.
        update_columns(status: previous) # rubocop:disable Rails/SkipsModelValidations
        raise e
      end
    end

    # ~1.2k queries at 54 people: the request only flips the run to processing.
    def compute_later!(actor:)
      from = transaction do
        raise_unless %w[draft review processing]
        status.tap { update!(status: "processing") }
      end
      PayrollComputeJob.perform_later(self, from, actor)
    end

    def finalize!(actor:)
      raise_unless %w[review]
      raise_if_changed_after_compute # before the transaction, so the warning it writes outlives the refusal
      transaction do
        raise_unless %w[review]
        raise ActiveRecord::RecordInvalid.new(self), "no slips" if salary_slips.none?

        update!(status: "finalized", finalized_at: Time.current, finalized_by_id: actor&.id)
        # Finalizing freezes every slip in the run. Who did it, to how many
        # people, is the row an investigation starts from.
        audit!("payroll.finalized", actor, "slips" => salary_slips.count)
        book_loan_repayments!
      end
      Notifications.publish(
        "payroll.finalized",
        title: "Payroll #{label} finalized — #{salary_slips.count} slips, net #{Money.round2(total_net).to_s('F')}",
        path: "/admin/payroll_runs/#{id}"
      )
      true
    end

    # Two people approve a reviewed run, at least one of them able to run
    # payroll; the second approval finalizes and publishes it.
    def approve!(actor:)
      raise_unless %w[review]
      unless HrLite.can?(actor, "payroll.approve", scope: :all)
        raise ActiveRecord::RecordInvalid.new(self), "not an approver"
      end
      # Whoever can run payroll publishes alone; an approver who cannot needs one who can.
      unless HrLite.can?(actor, "payroll.manage", scope: :all)
        if first_approved_by_id.nil?
          raise_if_changed_after_compute # a first approval would be of numbers a recompute replaces
          return stamp_first_approval!(actor)
        end
        if first_approved_by_id == actor.id || !HrLite.can?(first_approved_by, "payroll.manage", scope: :all)
          raise ActiveRecord::RecordInvalid.new(self), "needs a second, different approver"
        end
      end

      finalize!(actor: actor) && publish!(actor: actor)
    end

    def blocking_warnings = warnings.grep(BLOCKING_WARNING)

    # The 3rd-of-month backstop: a clean run nobody finished approving is
    # approved by the system and says so; a run with blocking warnings waits.
    def auto_approve!
      raise_unless %w[review]
      return false if blocking_warnings.any? || changed_after_compute?

      update!(auto_approved_at: Time.current)
      audit!("payroll.auto_approved", nil, "slips" => salary_slips.count)
      finalize!(actor: nil) && publish!(actor: nil)
    end

    def unlock!(actor:)
      transaction do
        raise_unless %w[finalized]
        update!(status: "review")
        # The slips are editable again, so the repayments booked at finalize
        # have to come back off the loans — otherwise unlocking and
        # refinalizing takes the instalment twice.
        unbook_loan_repayments!
        # Reopening frozen slips for editing is the single most sensitive
        # transition in the module — it is the one that has to leave a trace.
        audit!("payroll.unlocked", actor, "slips" => salary_slips.count)
      end
      true
    end

    def publish!(actor:)
      transaction do
        raise_unless %w[finalized]
        update!(status: "published", published_at: Time.current, published_by_id: actor&.id)
        audit!("payroll.published", actor, "slips" => salary_slips.count)
        # The claims these slips carry are paid now.
        Expense.awaiting_reimbursement.where(reimbursed_in: period_month, user_id: salary_slips.select(:user_id))
               .update_all(status: "reimbursed", updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
      end

      # config.slip_release_day holds the employee notice until the slip opens
      # (SalarySlip.released); leadership still hears at publish.
      day = HrLite.config.slip_release_day
      release_at = day && period_month.next_month.change(day: day).in_time_zone(HrLite.config.time_zone)
      if release_at&.future?
        notify_slips_ready(employees: false)
        SlipsReadyJob.set(wait_until: release_at).perform_later(self)
      else
        notify_slips_ready
      end
      true
    end

    # "Your salary slip is ready". SlipsReadyJob sends the employee half on
    # the release day, without repeating the leadership copy.
    def notify_slips_ready(employees: true, leadership: true)
      slips = employees ? salary_slips.includes(:user).to_a : []
      # Everyone is emailed — a final settlement matters most to the person who
      # has left — but a bell is only useful to someone who can still sign in,
      # and offboarding revokes that. Sending one pointed at a page they cannot
      # open is just noise in a place they will never look.
      exited = EmployeeProfile.where(user_id: slips.map(&:user_id))
                              .where(date_of_exit: ..Date.current)
                              .pluck(:user_id).to_set

      Notifications.publish(
        "payroll.published",
        title: "Your salary slip for #{label} is ready",
        body: "Open Earthly HR to view or download it.",
        path: "/salary_slips",
        bell_to: slips.reject { |slip| exited.include?(slip.user_id) }.map(&:user),
        email_to: slips.map(&:user),
        skip_leadership: !leadership
      )
    end

    # Ruby-side aggregates (amounts are encrypted — no SQL sums).
    def total_gross = sum_slips(:gross_earnings)
    def total_deductions = sum_slips(:total_deductions)
    def total_net = sum_slips(:net_pay)

    def total_employer_cost
      salary_slips.sum(BigDecimal(0)) do |slip|
        slip.employer_costs_hash.values.sum(BigDecimal(0)) { |v| Money.d(v) }
      end
    end

    private

    def stamp_first_approval!(actor)
      update!(first_approved_by_id: actor.id, first_approved_at: Time.current)
      audit!("payroll.approved", actor, "slips" => salary_slips.count, "step" => 1)
      others = HrLite.users_holding("payroll.approve", scope: :all).reject { |u| u.id == actor.id }
      Notifications.publish("payroll.approval_needed",
                            title: "Payroll #{label}: #{HrLite.display_name(actor)} approved — one more approval publishes it",
                            path: "/admin/payroll_runs/#{id}", bell_to: others, email_to: others)
      true
    end

    # A repayment is booked when the run is FINALIZED, never at compute: a
    # draft is recomputed as often as the operator likes, and each pass would
    # otherwise take another instalment off the loan.
    def book_loan_repayments!
      salary_slips.includes(:user).find_each do |slip|
        taken = slip.deduction_amount("loan_repayment")
        next unless taken.positive?

        remaining = taken
        Loan.active.where(user_id: slip.user_id).order(:starts_on).each do |loan|
          break unless remaining.positive?

          share = [ loan.instalment_for(period_month), remaining ].min
          next unless share.positive?

          loan.record_repayment!(period_month, share)
          remaining -= share
        end
      end
    end

    def unbook_loan_repayments!
      LoanRepayment.where(period_month: period_month)
                   .where(loan_id: Loan.where(user_id: salary_slips.select(:user_id)))
                   .destroy_all
      Loan.where(user_id: salary_slips.select(:user_id), status: "closed")
          .each { |loan| loan.update!(status: "active") if loan.outstanding.positive? }
    end

    # Amounts stay out of it on purpose: audit_logs is a plaintext table and
    # every slip amount in this module is encrypted. The row records WHO
    # moved the run and HOW FAR, never what anyone is paid.
    def audit!(action, actor, changes)
      AuditLog.record!(action: action, subject: self, actor: actor,
                       changes: changes.merge("period" => label))
    end

    def sum_slips(attribute)
      salary_slips.sum(BigDecimal(0)) { |slip| slip.public_send(attribute) || BigDecimal(0) }
    end

    # The slips no longer match their inputs: publishing would pay last week's numbers.
    def raise_if_changed_after_compute
      return unless changed_after_compute?

      raise ActiveRecord::RecordInvalid.new(self), "recompute first — something changed after compute"
    end

    # Leave, tickets, pay items and claims flag the run themselves. Every other
    # input (an HR attendance fix, a salary revision, a holiday) is caught here:
    # compute again in a savepoint, compare the payslips, roll back.
    def changed_after_compute?
      return true if warnings.grep(/after compute/).any?

      computed = slip_figures
      fresh = nil
      transaction(requires_new: true) do
        PayrollRunProcessor.call(self)
        fresh = slip_figures
        raise ActiveRecord::Rollback
      end
      reload
      return false if computed == fresh

      update!(warnings: warnings + [ "Pay inputs changed after compute — recompute" ])
      true
    rescue => e
      # Nothing was verified, so nothing is approved; the run says why, as a failed compute does.
      Rails.error.report(e)
      reload.update!(warnings: warnings | [ "The check after compute failed (#{e.message.truncate(150)}) — recompute" ])
      true
    end

    def slip_figures
      SalarySlip.where(payroll_run_id: id).order(:user_id).map { |slip| slip.attributes.except("id", "computed_at", "created_at", "updated_at") }
    end

    # Read again under the row lock: a request that loaded the run earlier
    # must not act on a status that has since moved.
    def raise_unless(allowed)
      lock!
      raise ActiveRecord::RecordInvalid.new(self), "invalid transition" unless allowed.include?(status)
    end

    def period_is_first_of_month
      return unless period_month
      return if period_month.day == 1

      errors.add(:period_month, "must be the 1st of a month")
    end

    # Days that have not happened yet score as `upcoming`, which payroll folds
    # into payable — so computing a month before it ends pays for days nobody
    # worked, and once finalized the slips are immutable.
    def period_is_a_closed_month
      return unless period_month
      return if period_month.end_of_month < Date.current

      errors.add(:period_month, "must be a month that has already ended")
    end

    def draft_only_destroy
      return if draft?

      errors.add(:base, "Only draft runs can be deleted")
      throw :abort
    end
  end
end
