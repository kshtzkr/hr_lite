module HrLite
  # Employee of the month, quarter or year. Leadership picks the winner; one
  # per period, editable (to correct the winner) but never deleted.
  class Award < ApplicationRecord
    include Audited

    KINDS = %w[month quarter year].freeze

    belongs_to :user, class_name: HrLite.config.user_class
    belongs_to :created_by, class_name: HrLite.config.user_class, optional: true

    validates :kind, inclusion: { in: KINDS }
    validates :period_start, :citation, presence: true
    validates :period_start, uniqueness: { scope: :kind, message: "already has a winner" }

    before_validation :normalise_period
    after_save_commit :notify, if: -> { saved_change_to_user_id? }

    scope :recent_first, -> { order(period_start: :desc, kind: :asc) }

    # The latest started award of each kind, month first.
    def self.current
      KINDS.filter_map { |kind| where(kind: kind, period_start: ..Date.current).order(period_start: :desc).first }
    end

    def title = "Employee of the #{kind}"
    def print_subject = "Printed certificate — #{title}, #{period_label}"
    def certificate_filename = "#{title.parameterize}-#{period_start}.pdf"

    # nil when the host has no PDF renderer.
    def certificate_pdf
      PdfRenderer.render(template: "hr_lite/awards/pdf", assigns: { award: self },
                         cache_key: [ "hr_lite_award_v1", id, updated_at.to_i, HrLite.display_name(user) ].join("/"))
    end

    def period_label
      case kind
      when "month" then period_start.strftime("%B %Y")
      when "quarter" then "Q#{(period_start.month - 1) / 3 + 1} #{period_start.year}"
      else period_start.year.to_s
      end
    end

    private

    def normalise_period
      return unless period_start

      self.period_start = { "month" => period_start.beginning_of_month, "quarter" => period_start.beginning_of_quarter,
                            "year" => period_start.beginning_of_year }.fetch(kind, period_start)
    end

    def notify
      Notifications.publish("award.won", title: "You are #{title} — #{period_label}", body: citation,
                                         path: "/awards/#{id}", bell_to: [ user ], email_to: [ user ], award: self)
      # The team hears who won, not the citation: that is written to the winner.
      team = HrLite.active_employees.reject { |member| member.id == user_id }
      Notifications.publish("award.team_notice", title: "#{HrLite.display_name(user)} is #{title} — #{period_label}",
                                                 path: "/awards/#{id}", bell_to: team, email_to: team)
    end
  end
end
