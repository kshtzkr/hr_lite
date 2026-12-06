module HrLite
  # An award HR names ("Employee", "Rockstar"…) of the month, quarter or year.
  # A period may have several winners, one row each, but a person holds one
  # award per kind and period. Nothing here sends: the AwardBatch an award was
  # sent in carries its notifications. Editable, never deleted.
  class Award < ApplicationRecord
    include Audited

    KINDS = %w[month quarter year].freeze
    # wkhtmltopdf options for the certificate: the design is a borderless landscape A4.
    CERTIFICATE_PDF = { orientation: "Landscape", disable_smart_shrinking: true, encoding: "UTF-8",
                        margin: { top: 0, bottom: 0, left: 0, right: 0 } }.freeze

    belongs_to :user, class_name: HrLite.config.user_class
    belongs_to :created_by, class_name: HrLite.config.user_class, optional: true
    belongs_to :batch, class_name: "HrLite::AwardBatch", optional: true, inverse_of: :awards

    normalizes :name, with: ->(name) { name.squish }

    validates :kind, inclusion: { in: KINDS }
    validates :name, presence: true, length: { maximum: 40 }
    validates :period_start, :citation, presence: true
    validate :one_award_per_period
    validate :winner_is_active, if: :will_save_change_to_user_id?

    before_validation :normalise_period

    scope :recent_first, -> { order(period_start: :desc, kind: :asc) }

    def self.human_attribute_name(attribute, options = {}) = attribute.to_s == "user" ? "Winner" : super

    # Every winner of each kind's latest started period, month first.
    def self.current
      KINDS.flat_map do |kind|
        latest = where(kind: kind, period_start: ..Date.current).maximum(:period_start)
        where(kind: kind, period_start: latest).includes(:user).order(:name, :id).to_a
      end
    end

    # Everyone but the winners: they hear it in their own email.
    def self.team_for(awards)
      winners = awards.map(&:user_id)
      HrLite.active_employees.reject { |member| winners.include?(member.id) }
    end

    # What the team reads about one Send: who won, never the citation.
    def self.team_notice(awards)
      award = awards.first
      names = awards.map { |a| HrLite.display_name(a.user) }.to_sentence
      { title: "#{names} #{awards.one? ? 'is' : 'are'} #{award.title} — #{award.period_label}", path: "/" }
    end

    def self.announce(awards)
      team = team_for(awards)
      Notifications.publish("award.team_notice", **team_notice(awards), bell_to: team, email_to: team)
    end

    def title = "#{name} of the #{kind}"
    def print_subject = "Printed certificate — #{title}, #{period_label}"
    def certificate_filename = "#{title.parameterize}-#{period_start}.pdf"

    # The winner's own message: the citation, and the certificate attached.
    def winner_notice = { title: "You are #{title} — #{period_label}", body: citation, path: "/awards/#{id}" }

    def notify_winner
      Notifications.publish("award.won", **winner_notice, bell_to: [ user ], email_to: [ user ], award: self)
    end

    # nil when the host has no PDF renderer. An unsaved preview is never cached.
    # UTF-8 because a preview skips the host's renderer, and its default encoding.
    def certificate_pdf
      key = [ "hr_lite_award_v2", id, updated_at.to_i, HrLite.display_name(user) ].join("/") if persisted?
      PdfRenderer.render(template: "hr_lite/awards/pdf", assigns: { award: self }, cache_key: key, options: CERTIFICATE_PDF)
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

    # The unique [user_id, kind, period_start] index is the guard; this names the person.
    def one_award_per_period
      return unless user_id && period_start && Award.where(user_id: user_id, kind: kind, period_start: period_start).where.not(id: id).exists?

      errors.add(:base, "#{HrLite.display_name(user)} already has an award for #{period_label}")
    end

    def winner_is_active
      return if user_id.nil? || HrLite.active_employees.any? { |member| member.id == user_id }

      errors.add(:base, "#{HrLite.display_name(user)} is not an active employee")
    end
  end
end
