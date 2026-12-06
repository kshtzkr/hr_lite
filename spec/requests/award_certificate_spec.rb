require "rails_helper"

RSpec.describe "Award certificate", type: :request, no_legacy_bridge: true do
  let(:meera) { user_with_roles(HrLite::Role::EMPLOYEE, name: "Meera") }
  let(:award) { HrLite::Award.create!(user: meera, kind: "month", period_start: Date.new(2026, 11, 1), citation: "Bonus of 5,000") }
  let(:token) { award.signed_id(purpose: :certificate) }

  before do
    HrLite.config.public_url_base = "https://hr.acme.test/hr"
    HrLite.config.render_pdf = ->(template:, assigns:, cache_key:, options:) { "%PDF #{template} #{options[:orientation]}" }
  end

  it "gives the winner the PDF, a LinkedIn link and a printed-copy request" do
    sign_in meera
    get "/hr/awards/#{award.id}"
    expect(response.body).to include("linkedin.com/sharing/share-offsite/?url=#{CGI.escape("https://hr.acme.test/hr/awards/shared/#{token}")}")
    get "/hr/awards/#{award.id}.pdf"
    expect(response.body).to eq("%PDF hr_lite/awards/pdf Landscape")

    post "/hr/hr_requests", params: { hr_request: { category: "award_certificate", subject: award.print_subject } }
    get "/hr/awards/#{award.id}"
    expect(response.body).to include("Printed copy requested on")
    expect(response.body).not_to include("Request printed copy")
  end

  it "still emails the winner when the certificate cannot be rendered" do
    ActionMailer::Base.deliveries.clear
    HrLite.config.render_pdf = ->(**) { raise "wkhtmltopdf died" }
    perform_enqueued_jobs { award.notify_winner }
    expect(ActionMailer::Base.deliveries.find { |mail| mail.to == [ meera.email ] }.attachments).to be_empty
  end

  it "keeps a colleague out of someone else's certificate, and lets HR in" do
    sign_in user_with_roles(HrLite::Role::EMPLOYEE)
    get "/hr/awards/#{award.id}"
    expect(response).to have_http_status(:not_found)
    get "/hr/awards/#{award.id}.pdf"
    expect(response).to have_http_status(:not_found)

    sign_in user_with_roles(HrLite::Role::LEADERSHIP)
    get "/hr/awards/#{award.id}"
    expect(response.body).to include("Open certificate")
    expect(response.body).not_to include("LinkedIn", "Request printed copy")
  end

  it "opens the shared page without a login, and never shows the citation" do
    get "/hr/awards/shared/#{token}"
    expect(response.body).to include("Meera", "Employee of the month", "November 2026", "og:title")
    expect(response.body).not_to include("Bonus")
    get "/hr/awards/shared/#{token}.pdf"
    expect(response.body).to start_with("%PDF")
    get "/hr/awards/shared/nope"
    expect(response).to have_http_status(:not_found)
  end
end
