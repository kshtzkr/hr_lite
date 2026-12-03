require "rails_helper"

RSpec.describe "Award certificate", type: :request, no_legacy_bridge: true do
  let(:meera) { user_with_roles(HrLite::Role::EMPLOYEE, name: "Meera") }
  let(:award) { HrLite::Award.create!(user: meera, kind: "month", period_start: Date.new(2026, 11, 1), citation: "Bonus of 5,000") }
  let(:token) { award.signed_id(purpose: :certificate) }

  before do
    HrLite.config.public_url_base = "https://hr.acme.test/hr"
    HrLite.config.render_pdf = ->(template:, assigns:, cache_key:) { "%PDF #{template}" }
  end

  it "gives the winner the PDF, a LinkedIn link and a printed-copy request" do
    sign_in meera
    get "/hr/awards/#{award.id}"
    expect(response.body).to include("linkedin.com/sharing/share-offsite/?url=#{CGI.escape("https://hr.acme.test/hr/awards/shared/#{token}")}")
    get "/hr/awards/#{award.id}.pdf"
    expect(response.body).to eq("%PDF hr_lite/awards/pdf")

    post "/hr/hr_requests", params: { hr_request: { category: "award_certificate", subject: award.print_subject } }
    get "/hr/awards/#{award.id}"
    expect(response.body).to include("Printed copy requested on")
    expect(response.body).not_to include("Request printed copy")
  end

  it "tells the rest of the team who won, without the citation" do
    dev = user_with_roles(HrLite::Role::EMPLOYEE, name: "Dev")
    bells = []
    HrLite.config.notify = ->(**kw) { bells << kw }
    award

    notice = bells.select { |b| b[:kind] == "award.team_notice" }
    expect(notice.map { |b| b[:user] }).to eq([ dev ])
    expect(notice.first).to include(title: "Meera is Employee of the month — November 2026", body: nil)
  end

  it "attaches the certificate to the winner's email, not the team's" do
    dev = user_with_roles(HrLite::Role::EMPLOYEE, name: "Dev")
    perform_enqueued_jobs { award }

    by_to = ActionMailer::Base.deliveries.index_by { |mail| mail.to.first }
    expect(by_to[meera.email].attachments.map(&:filename)).to eq([ "employee-of-the-month-2026-11-01.pdf" ])
    expect(by_to[dev.email].attachments).to be_empty
  end

  it "still emails the winner when the certificate cannot be rendered" do
    HrLite.config.render_pdf = ->(**) { raise "wkhtmltopdf died" }
    perform_enqueued_jobs { award }
    expect(ActionMailer::Base.deliveries.find { |mail| mail.to == [ meera.email ] }.attachments).to be_empty
  end

  it "offers a colleague the certificate only" do
    sign_in user_with_roles(HrLite::Role::EMPLOYEE)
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
