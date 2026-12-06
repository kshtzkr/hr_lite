module HrLite
  class ApplicationMailer < ActionMailer::Base
    layout "hr_lite/mailer"
    self.delivery_job = HrLite::MailDeliveryJob
  end
end
