require "rails_helper"

RSpec.describe "Awards admin and Home card", type: :request, no_legacy_bridge: true do
  include ActiveJob::TestHelper

  let(:lead) { user_with_roles(HrLite::Role::LEADERSHIP, name: "Asha") }
  let(:meera) { user_with_roles(HrLite::Role::EMPLOYEE, name: "Meera") }
  let(:ravi) { user_with_roles(HrLite::Role::EMPLOYEE, name: "Ravi") }
  let(:month) { Date.current.strftime("%B %Y") }
  let(:filename) { "rockstar-of-the-month-#{Date.current.beginning_of_month}.pdf" }
  let(:fields) { { name: " Rockstar ", kind: "month", period_start: Date.current, user_ids: [ "", meera.id, ravi.id ], citation: %(Rebooked 12 pax "<script>alert(1)</script>) } }

  before do
    ActionMailer::Base.deliveries.clear
    HrLite.config.public_url_base = "https://hr.acme.test/hr"
    HrLite.config.render_pdf = ->(template:, assigns:, cache_key:, options:) { "%PDF #{assigns[:award].title}, #{assigns[:award].user.name}" }
  end

  # Previews the batch and returns the sealed token its Send and Edit carry.
  def preview(award = fields)
    post "/hr/admin/awards/preview", params: { award: award }
    CGI.unescapeHTML(response.body[/name="token" value="([^"]+)"/, 1].to_s)
  end

  def frames = Nokogiri::HTML(response.body).css("iframe")
  def pdf_links = Nokogiri::HTML(response.body).css("a[target=_blank]").to_h { |link| [ link.ancestors("details").css("summary").text.strip, link["href"] ] }
  def saved = [ HrLite::Award.count, HrLite::AwardBatch.count, enqueued_jobs.size ]

  it "previews each winner's own email and certificate, and the team's notice, saving and queueing nothing" do
    sign_in lead
    get "/hr/admin/awards/new"
    expect(response.body).to include("Award name", "Winners", "Only the winners see this, in their email.", "Preview")

    expect { preview }.not_to(change { saved })
    expect(response.body).to include("2 winners", "To #{meera.email}", "To #{ravi.email}", "Attached: #{filename}", "Everyone else (1 person)")
    by_title = frames.to_h { |frame| [ frame["title"], frame["srcdoc"] ] }
    expect(by_title.keys).to eq([ "Email to Meera", "Certificate for Meera", "Email to Ravi", "Certificate for Ravi", "Email to everyone else" ])
    expect(frames.map { |frame| frame["sandbox"] }).to all(eq(""))
    expect(by_title["Email to Ravi"]).to include("You are Rockstar of the month — #{month}", "Rebooked 12 pax")
    expect(by_title["Certificate for Ravi"]).to include("ROCKSTAR OF THE MONTH", "Ravi", Date.current.strftime("%-d %B %Y"))
    expect(by_title["Email to everyone else"]).to include("Meera and Ravi are Rockstar of the month — #{month}")
    expect(by_title["Email to everyone else"]).not_to include("Rebooked")
    expect(response.body).not_to include("<script>alert")
  end

  it "keeps every value on Edit, opens each winner's real PDF, and sends what was previewed exactly once" do
    sign_in lead
    token = preview
    links = pdf_links
    expect(links.keys).to eq(%w[Meera Ravi])
    expect(links.values).to all(match(%r{\A/hr/admin/awards/certificate\.pdf\?token=[^&]+\z}))
    post "/hr/admin/awards/preview", params: { token: token, edit: "1" }
    form = Nokogiri::HTML(response.body)
    expect(form.at_css("#award_name")["value"]).to eq("Rockstar")
    expect(form.css("#award_user_ids option[selected]").map(&:text)).to eq(%w[Meera Ravi])
    expect(form.at_css("#award_citation").text.strip).to eq(fields[:citation])

    expect { get links["Ravi"] }.not_to(change { saved })
    expect([ response.media_type, response.body ]).to eq([ "application/pdf", "%PDF Rockstar of the month, Ravi" ])
    expect(response.headers["Content-Disposition"]).to include("inline", filename)
    HrLite.config.render_pdf = nil
    get links["Meera"]
    expect(response).to have_http_status(:not_found)

    expect { post "/hr/admin/awards", params: { token: token } }
      .to change(HrLite::Award, :count).by(2).and have_enqueued_job(HrLite::AwardAnnounceJob).exactly(:once)
    expect(flash[:notice]).to eq("Sent. Meera and Ravi are Rockstar of the month — #{month}.")
    expect(HrLite::Award.all).to all(have_attributes(name: "Rockstar", batch: HrLite::AwardBatch.sole, created_by_id: lead.id))

    expect { post "/hr/admin/awards", params: { token: token } }.not_to(change { saved })
    expect(flash[:notice]).to eq("Already sent.")
  end

  it "emails each winner their own certificate and everyone else one notice, honouring a team-notice opt-out" do
    dev = user_with_roles(HrLite::Role::EMPLOYEE, name: "Dev")
    HrLite.config.email_opt_out = ->(event, user) { event == "award.team_notice" && user == lead }
    sign_in lead
    token = preview
    perform_enqueued_jobs { post "/hr/admin/awards", params: { token: token } }

    mails = ActionMailer::Base.deliveries.index_by { |mail| mail.to.first }
    expect(mails.keys).to contain_exactly(meera.email, ravi.email, dev.email)
    [ meera, ravi ].each do |winner|
      expect(mails[winner.email].attachments.map { |file| [ file.filename, file.decoded ] }).to eq([ [ filename, "%PDF Rockstar of the month, #{winner.name}" ] ])
    end
    expect(mails[meera.email].html_part.decoded).to include("Rebooked 12 pax")
    expect(mails[dev.email]).to have_attributes(subject: "Meera and Ravi are Rockstar of the month — #{month}", attachments: [])
    expect(mails[dev.email].html_part.decoded).not_to include("Rebooked")
  end

  it "lets only one of two simultaneous Sends through" do
    sign_in lead
    allow(SecureRandom).to receive(:uuid).and_return("one-send")
    token = preview
    # The other click claimed the batch first; this one had already passed its "sent already?" check.
    HrLite::AwardBatch.create!(token: "one-send")
    allow(HrLite::AwardBatch).to receive(:exists?).and_return(false)

    expect { post "/hr/admin/awards", params: { token: token } }.not_to(change { saved })
    expect(flash[:alert]).to eq("Nothing sent: this was sent already, or a winner already has an award for that period.")
  end

  it "refuses a token that was changed, has expired, was previewed by someone else or was made for a PDF link" do
    sign_in lead
    token = preview
    pdf = pdf_links["Meera"]
    kiran = user_with_roles(HrLite::Role::LEADERSHIP, name: "Kiran")
    [ -> { post "/hr/admin/awards", params: { token: token.reverse } },
      -> { post "/hr/admin/awards", params: { token: CGI.unescape(pdf[/token=([^&]+)/, 1]) } },
      -> { get "/hr/admin/awards/certificate.pdf", params: { token: token } },
      -> { travel(61.minutes) { get pdf } },
      -> { travel(61.minutes) { post "/hr/admin/awards", params: { token: token } } },
      -> { sign_in(kiran) && get(pdf) },
      -> { post("/hr/admin/awards", params: { token: token }) } ].each do |send|
      send.call
      expect(response).to redirect_to("/hr/admin/awards/new")
      expect(flash[:alert]).to eq("That preview expired or was changed. Preview it again.")
    end
    expect(saved).to eq([ 0, 0, 0 ])
  end

  it "says what is wrong instead of previewing" do
    HrLite::Award.create!(user: meera, kind: "month", period_start: Date.current, citation: "x")
    sign_in lead
    { { user_ids: [ meera.id ] } => "Meera already has an award for #{month}",
      { user_ids: [ "" ] } => "Winner must exist",
      { name: "x" * 41 } => "Name is too long" }.each do |change, error|
      preview(fields.merge(change))
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.body).to include(error)
    end
  end

  it "edits quietly unless the winner changes, and then tells the new winner and the team" do
    award = HrLite::Award.create!(user: meera, kind: "quarter", period_start: Date.current, citation: "x")
    HrLite::Award.create!(user: ravi, kind: "quarter", period_start: Date.current.next_quarter, citation: "z")
    sign_in lead
    get "/hr/admin/awards/#{award.id}/edit"
    expect(response.body).to include("Winner", "Save")

    expect { patch "/hr/admin/awards/#{award.id}", params: { award: { citation: "y", name: "Superstar" } } }.not_to have_enqueued_job
    expect(award.reload).to have_attributes(citation: "y", title: "Superstar of the quarter", batch: nil)

    expect { patch "/hr/admin/awards/#{award.id}", params: { award: { user_id: ravi.id } } }
      .to have_enqueued_job(HrLite::AwardAnnounceJob).with(kind_of(Integer)).exactly(:once)
    expect(award.reload.batch.awards).to eq([ award ])
    trail = HrLite::AuditLog.where(subject_type: "HrLite::Award", subject_id: award.id, action: "update").last
    expect(trail).to have_attributes(actor: lead, audited_changes: include("user_id" => [ meera.id, ravi.id ]))

    patch "/hr/admin/awards/#{award.id}", params: { award: { period_start: Date.current.next_quarter } }
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.body).to include("Ravi already has an award for")
    patch "/hr/admin/awards/#{award.id}", params: { award: { citation: "" } }
    expect(response).to have_http_status(:unprocessable_entity)
  end

  it "shows everyone who won on Home and in their timeline, and the citation and certificate only to the winner" do
    award = HrLite::Award.create!(user: meera, name: "Rockstar", kind: "month", period_start: Date.current, citation: "Rebooked 14 pax")
    sign_in ravi
    get "/hr"
    expect(response.body).to include("Awards", "Meera", "Rockstar of the month")
    expect(response.body).not_to include("Rebooked 14 pax", %(href="/hr/awards/#{award.id}"))
    get "/hr/people/#{meera.id}/timeline"
    expect(response.body).to include("Rockstar of the month")
    expect(response.body).not_to include("Rebooked 14 pax")

    sign_in meera
    get "/hr"
    expect(response.body).to include("Rebooked 14 pax", %(href="/hr/awards/#{award.id}"))
    get "/hr/timeline"
    expect(response.body).to include("Rebooked 14 pax")
  end

  it "keeps managers out" do
    sign_in user_with_roles(HrLite::Role::MANAGER)
    get "/hr/admin/awards"
    expect(response).to redirect_to("/hr/")
  end
end
