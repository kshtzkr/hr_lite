module HrLite
  # Central event bus. Domain code publishes an event; the per-event channel
  # row (host-overridable via config.notification_matrix) decides which
  # channels fire. Channel semantics:
  #
  #   bell:             in-app notification (config.notify) to `bell_to` users
  #   email:            EventMailer to each `email_to` user
  #   leadership_email: ONE email to every configured leadership address
  #   leadership_bell:  in-app notification to each leadership user record
  #
  # Recipients are computed by the publishing site (it knows the domain);
  # the matrix is purely the on/off routing table.
  module Notifications
    DEFAULT_MATRIX = {
      "leave.requested"       => { bell: true,  email: true,  leadership_email: true,  leadership_bell: true  },
      "leave.approved"        => { bell: true,  email: true,  leadership_email: true,  leadership_bell: false },
      "leave.rejected"        => { bell: true,  email: true,  leadership_email: true,  leadership_bell: false },
      "leave.cancelled"       => { bell: true,  email: false, leadership_email: true,  leadership_bell: false },
      "attendance.flagged"    => { bell: true,  email: false, leadership_email: false, leadership_bell: false },
      "attendance.regularized" => { bell: true, email: true,  leadership_email: true,  leadership_bell: false },
      "attendance.missed_check_in"  => { bell: true, email: true, leadership_email: false, leadership_bell: false },
      "attendance.missed_check_out" => { bell: true, email: true, leadership_email: false, leadership_bell: false },
      "attendance.short_day" => { bell: true, email: true, leadership_email: false, leadership_bell: false },
      "attendance.penalty_removed" => { bell: true, email: true, leadership_email: false, leadership_bell: false },
      "payroll.finalized"     => { bell: false, email: false, leadership_email: true,  leadership_bell: true  },
      "ca.flagged" => { bell: true, email: true, leadership_email: false, leadership_bell: false },
      "ca.reminder" => { bell: true, email: true, leadership_email: false, leadership_bell: false },
      "ca.overdue" => { bell: true, email: true, leadership_email: false, leadership_bell: false },
      "payroll.approval_needed" => { bell: true, email: true, leadership_email: false, leadership_bell: false },
      "payroll.overdue" => { bell: true, email: true, leadership_email: false, leadership_bell: false },
      "payroll.published"     => { bell: true,  email: true,  leadership_email: true,  leadership_bell: false },
      "kudos.mentioned"       => { bell: true,  email: true,  leadership_email: false, leadership_bell: false },
      "appraisal.shared"      => { bell: true,  email: true,  leadership_email: true,  leadership_bell: false },
      "promotion.recorded"    => { bell: true,  email: true,  leadership_email: true,  leadership_bell: true  },
      "pip.started" => { bell: true, email: true, leadership_email: false, leadership_bell: false },
      "pip.closed" => { bell: true, email: true, leadership_email: false, leadership_bell: false },
      "award.won" => { bell: true, email: true, leadership_email: false, leadership_bell: false },
      "award.team_notice" => { bell: true, email: true, leadership_email: false, leadership_bell: false },
      "policy.changed"        => { bell: false, email: false, leadership_email: true,  leadership_bell: true  },
      # An approval past its deadline. Leadership hears too — a decision
      # nobody is making is a process problem, not just one person's inbox.
      "approval.escalated"    => { bell: true,  email: true,  leadership_email: true,  leadership_bell: false },
      # Tax declarations. The submission bells whoever verifies them; the
      # decision goes back to the employee, whose year's TDS depends on it.
      "tax.declaration_submitted" => { bell: true, email: false, leadership_email: false, leadership_bell: false },
      "tax.declaration_decided"   => { bell: true, email: true,  leadership_email: false, leadership_bell: false },
      # A document about to lapse — a passport or a visa is somebody's right
      # to work, and finding out late is the whole problem.
      "document.expiring"     => { bell: true,  email: true,  leadership_email: true,  leadership_bell: false },
      "expense.submitted"     => { bell: true,  email: false, leadership_email: false, leadership_bell: false },
      "expense.approved"      => { bell: true,  email: true,  leadership_email: false, leadership_bell: false },
      "expense.rejected"      => { bell: true,  email: true,  leadership_email: false, leadership_bell: false },
      "expense.reimbursed"    => { bell: true,  email: true,  leadership_email: false, leadership_bell: false },
      "hr_request.raised"     => { bell: true,  email: true,  leadership_email: false, leadership_bell: false },
      "hr_request.assigned"   => { bell: true,  email: false, leadership_email: false, leadership_bell: false },
      "hr_request.resolved"   => { bell: true,  email: true,  leadership_email: false, leadership_bell: false },
      "policy.published"      => { bell: true,  email: true,  leadership_email: false, leadership_bell: false },
      "holiday.published"     => { bell: true,  email: true,  leadership_email: false, leadership_bell: false },
      "digest.daily"          => { bell: false, email: false, leadership_email: true,  leadership_bell: false },
      # 10am team emails (TeamNoticesJob) to every current employee; skipped when the list is empty.
      "leave.out_today"       => { bell: false, email: true,  leadership_email: false, leadership_bell: false },
      "birthday.today"        => { bell: false, email: true,  leadership_email: false, leadership_bell: false },
      "resignation.submitted" => { bell: true,  email: false, leadership_email: true,  leadership_bell: true  },
      "resignation.accepted"  => { bell: true,  email: true,  leadership_email: true,  leadership_bell: false },
      "resignation.withdrawn" => { bell: true,  email: false, leadership_email: true,  leadership_bell: false },
      "employee.onboarded"    => { bell: true,  email: true,  leadership_email: true,  leadership_bell: false },
      "payroll.draft_ready"   => { bell: true,  email: true,  leadership_email: false, leadership_bell: false },
      "leave.team_notice"     => { bell: true,  email: true,   leadership_email: false, leadership_bell: false },
      "comp_off.requested"    => { bell: true,  email: false, leadership_email: true,  leadership_bell: true  },
      "comp_off.approved"     => { bell: true,  email: true,  leadership_email: true,  leadership_bell: false },
      "comp_off.rejected"     => { bell: true,  email: true,  leadership_email: false, leadership_bell: false },
      "comp_off.cancelled"    => { bell: true,  email: false, leadership_email: true,  leadership_bell: false },
      "regularization.requested" => { bell: true, email: false, leadership_email: true,  leadership_bell: false },
      "regularization.approved"  => { bell: true, email: true,  leadership_email: true,  leadership_bell: false },
      "regularization.rejected"  => { bell: true, email: true,  leadership_email: false, leadership_bell: false },
      "regularization.cancelled" => { bell: true, email: false, leadership_email: true,  leadership_bell: false },
      "wfh.requested"         => { bell: true,  email: false, leadership_email: true,  leadership_bell: false },
      "wfh.approved"          => { bell: true,  email: true,  leadership_email: false, leadership_bell: false },
      "wfh.rejected"          => { bell: true,  email: true,  leadership_email: false, leadership_bell: false },
      "wfh.cancelled"         => { bell: true,  email: false, leadership_email: false, leadership_bell: false },
      "work_location.requested" => { bell: true, email: false, leadership_email: false, leadership_bell: false },
      "work_location.approved"  => { bell: true, email: true,  leadership_email: false, leadership_bell: false },
      "work_location.rejected"  => { bell: true, email: true,  leadership_email: false, leadership_bell: false }
    }.freeze

    class << self
      # DEFAULT under the host override: a host matrix pinned on an older
      # gem version keeps working when new events ship (rows it doesn't
      # know about fall back to the defaults instead of vanishing).
      def matrix
        DEFAULT_MATRIX.merge(HrLite.config.notification_matrix || {})
      end

      # `leadership:` overrides title/body/path for the leadership copies of an
      # event. Some events are written in the second person and point at an
      # employee-scoped path ("Your appraisal has been shared", /appraisals/7):
      # fanned out verbatim, leadership read them as being about themselves and
      # followed a link their own scope 404s or resolves to their own record.
      # `skip_leadership:` is for a delayed employee half of an event whose
      # leadership copy already went out.
      def publish(event, title:, body: nil, path: nil, bell_to: [], email_to: [], lines: [],
                  diff: nil, link_url: nil, leadership: {}, skip_leadership: false, award: nil)
        row = matrix[event.to_s]
        unless row
          Rails.logger.warn("[hr_lite] unknown notification event #{event}")
          return
        end

        lead_title = leadership[:title] || title
        lead_body = leadership.key?(:body) ? leadership[:body] : body
        lead_path = leadership[:path] || path

        deliver_bells(event, row, bell_to, title, body, path)
        deliver_emails(event, row, email_to, title, body, path, lines, link_url, award)
        return if skip_leadership

        deliver_leadership_email(event, row, lead_title, lead_body, lead_path, lines, diff)
        deliver_leadership_bells(event, row, bell_to, lead_title, lead_body, lead_path)
        nil
      end

      private

      def deliver_bells(event, row, bell_to, title, body, path)
        return unless row[:bell]

        Array(bell_to).compact.uniq.each do |user|
          HrLite.notify(user: user, kind: event.to_s, title: title, body: body, path: path)
        end
      end

      def deliver_emails(event, row, email_to, title, body, path, lines, link_url = nil, award = nil)
        return unless row[:email]

        # Rescued PER RECIPIENT. Wrapping the whole loop meant one bad address
        # or a single enqueue failure silently dropped everyone after it — on
        # a team-wide leave notice, most of the team.
        users = Array(email_to).compact.uniq
        # One query for everyone's Busy/Meeting end, not one per recipient.
        held_until = HrLite.config.office_geofence ? WorkStatus.do_not_disturb_for(users.map(&:id)) : {}
        users.each do |user|
          next if user.email.blank? || HrLite.config.email_opt_out&.call(event.to_s, user)

          begin
            mail = EventMailer.event(to: user.email, subject: title, heading: title,
                                     body: body, lines: lines, path: path, link_url: link_url, award: award)
            # Busy or in a meeting: the email waits until that ends.
            held = held_until[user.id]
            held ? mail.deliver_later(wait_until: held) : mail.deliver_later
          rescue => e
            HrLite.record_failure("#{event}.email", e, subject: user)
          end
        end
      end

      def deliver_leadership_email(event, row, title, body, path, lines, diff)
        return unless row[:leadership_email]

        recipients = HrLite.config.leadership_emails.map { |e| e.to_s.strip }.reject(&:empty?)
        return if recipients.empty?

        EventMailer.leadership(to: recipients, subject: "[HR] #{title}", heading: title,
                               body: body, lines: lines, diff: diff, path: path, event: event.to_s)
                   .deliver_later
      rescue => e
        HrLite.record_failure("#{event}.leadership_email", e)
      end

      def deliver_leadership_bells(event, row, bell_to, title, body, path)
        return unless row[:leadership_bell]

        already = Array(bell_to).compact
        HrLite.leadership_users.each do |leader|
          next if already.any? { |u| u.id == leader.id }

          HrLite.notify(user: leader, kind: event.to_s, title: title, body: body, path: path)
        end
      rescue => e
        HrLite.record_failure("#{event}.leadership_bell", e)
      end
    end
  end
end
