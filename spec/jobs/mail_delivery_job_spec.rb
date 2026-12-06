require "rails_helper"

RSpec.describe HrLite::MailDeliveryJob do
  include ActiveJob::TestHelper

  it "retries an email whose SMTP hop timed out, and sends it once" do
    ActionMailer::Base.deliveries.clear
    attempts = 0
    allow_any_instance_of(Mail::Message).to receive(:deliver).and_wrap_original do |original, *args|
      attempts += 1
      raise Net::OpenTimeout if attempts == 1

      original.call(*args)
    end
    HrLite::EventMailer.event(to: "meera@x.test", subject: "Hi", heading: "Hi").deliver_later

    perform_enqueued_jobs
    expect(ActionMailer::Base.deliveries).to be_empty
    perform_enqueued_jobs
    expect(ActionMailer::Base.deliveries.map(&:to)).to eq([ [ "meera@x.test" ] ])
  end
end
