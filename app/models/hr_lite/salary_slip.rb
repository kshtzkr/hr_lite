module HrLite
  # One employee-month. All MONEY is snapshotted (encrypted JSON line items +
  # encrypted totals); identity numbers (PAN/UAN/bank) render live from the
  # profile — a typo fix must flow to old slips, and duplicating encrypted
  # PII per month multiplies liability. Visibility and immutability delegate
  # to the run's lifecycle.
  class SalarySlip < ApplicationRecord
    include EncryptedMoney

    # Deductions payroll may leave off one person's slip for one month.
    SKIPPABLE = { "lop" => "Unpaid leave days", "pf" => "Provident fund", "esi" => "ESI", "pt" => "Professional tax",
                  "other" => "Other deductions", "loan" => "Loan repayment", "tds" => "Income tax (TDS)" }.freeze

    belongs_to :payroll_run
    belongs_to :user, class_name: HrLite.config.user_class

    encrypts :earnings, :deductions, :employer_costs, :tax_details
    encrypted_money :tds_override, :gross_earnings, :total_deductions, :net_pay

    validates :period_month, presence: true, uniqueness: { scope: :user_id }
    validates :user_id, uniqueness: { scope: :payroll_run_id }
    before_save :ensure_run_editable
    before_destroy :ensure_run_editable

    scope :published, -> { joins(:payroll_run).where(hr_lite_payroll_runs: { status: "published" }) }
    # What an employee may open: published, and with config.slip_release_day
    # only from that day of the next month (day 10: October's slip on 10 Nov).
    scope :released, ->(on: Date.current) {
      day = HrLite.config.slip_release_day
      day ? published.where(period_month: ..(on - (day - 1)).beginning_of_month.prev_month) : published
    }
    # What counts as already paid for tax-to-date. A finalized run is money
    # already decided; waiting for publication made the next month's TDS
    # projection read those earnings as zero.
    scope :settled, -> { joins(:payroll_run).where(hr_lite_payroll_runs: { status: %w[finalized published] }) }
    scope :recent_first, -> { order(period_month: :desc) }

    def published?
      payroll_run.published?
    end

    def earnings_rows = parse_json(earnings)
    def deductions_rows = parse_json(deductions)
    def employer_costs_hash = parse_json(employer_costs, fallback: {})
    def tax_details_hash = parse_json(tax_details, fallback: {})

    def effective_lop_days
      lop_override || lop_days
    end

    # Indian FY (Apr 1) to-date sums of SETTLED slips before this period —
    # feeds the TDS projector and the slip's YTD table.
    def self.fy_to_date(user, period_month)
      fy_start = FinancialYear.start_for(period_month)
      slips = settled.where(user_id: user.id)
                     .where(period_month: fy_start...period_month)
      {
        gross: slips.sum(BigDecimal(0)) { |s| s.gross_earnings || BigDecimal(0) },
        tds: slips.sum(BigDecimal(0)) { |s| Money.d(s.deduction_amount("tds")) },
        months: slips.count
      }
    end

    def deduction_amount(code)
      row = deductions_rows.find { |r| r["code"] == code }
      row ? Money.d(row["amount"]) : BigDecimal(0)
    end

    # Bump the version when the PDF template changes, or the old layout serves until the cache expires.
    def pdf_cache_key
      [ "hr_lite_slip_v6", id, updated_at.to_i, payroll_run.status, user_profile&.updated_at.to_i,
        user.updated_at.to_i, Digest::MD5.hexdigest(HrLite.config.company.call.to_s) ].join("/")
    end

    def user_profile
      @user_profile ||= EmployeeProfile.find_by(user_id: user_id)
    end

    private

    def parse_json(raw, fallback: [])
      raw.blank? ? fallback : JSON.parse(raw)
    end

    def ensure_run_editable
      return if payroll_run.nil? || payroll_run.editable?
      # The lifecycle transitions themselves touch only the run row, never
      # slip attributes — any slip write outside draft/processing/review is
      # a bug or tampering.
      raise ActiveRecord::ReadOnlyRecord, "slips are immutable once the run is finalized"
    end
  end
end
