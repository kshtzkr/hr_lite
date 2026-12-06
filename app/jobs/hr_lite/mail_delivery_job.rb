require "net/smtp"

module HrLite
  # Every HR email is its own job, so a retry re-sends only the mail that
  # failed. A flaky SMTP hop is retried here instead of parking the job.
  class MailDeliveryJob < ActionMailer::MailDeliveryJob
    retry_on Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNRESET, Errno::ECONNREFUSED, Net::SMTPServerBusy,
             wait: :polynomially_longer, attempts: 5
  end
end
