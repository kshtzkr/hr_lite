require "rails_helper"

RSpec.describe HrLite::Award do
  let(:user) { create(:user, name: "Meera") }
  let(:ravi) { create(:user, name: "Ravi") }

  def award(**attrs) = described_class.new(user: user, kind: "month", period_start: Date.new(2027, 8, 1), citation: "a", **attrs)
  def errors_on_save(record) = record.tap(&:validate).errors.full_messages

  it "labels each period and finds every winner of each kind's latest started period" do
    travel_to(Date.new(2027, 8, 20)) do
      month = described_class.create!(user: user, kind: "month", period_start: Date.new(2027, 8, 9), citation: "a")
      rockstar = described_class.create!(user: ravi, name: "Rockstar", kind: "month", period_start: Date.new(2027, 8, 1), citation: "r")
      described_class.create!(user: user, kind: "month", period_start: Date.new(2027, 7, 1), citation: "b")
      described_class.create!(user: user, kind: "month", period_start: Date.new(2027, 9, 1), citation: "future")
      quarter = described_class.create!(user: user, kind: "quarter", period_start: Date.new(2027, 8, 1), citation: "c")
      year = described_class.create!(user: user, kind: "year", period_start: Date.new(2027, 3, 3), citation: "d")

      expect([ month, quarter, year ].map(&:period_label)).to eq([ "August 2027", "Q3 2027", "2027" ])
      expect(quarter.period_start).to eq(Date.new(2027, 7, 1))
      expect(described_class.current).to eq([ month, rockstar, quarter, year ])
    end
  end

  it "lets a period have several winners but gives each person one award per period" do
    award.save!
    expect(award(user: ravi)).to be_valid

    twice = award(name: "Rockstar")
    expect(twice).not_to be_valid
    expect(twice.errors.full_messages).to eq([ "Meera already has an award for August 2027" ])
    expect { twice.save(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "takes any award name up to 40 characters, tidied, and puts it in the title" do
    expect(award(name: "  Rock   star ").title).to eq("Rock star of the month")
    expect(errors_on_save(award(name: " "))).to eq([ "Name can't be blank" ])
    expect(errors_on_save(award(name: "x" * 41))).to eq([ "Name is too long (maximum is 40 characters)" ])
    expect(errors_on_save(award(user: nil))).to eq([ "Winner must exist" ])
  end

  it "refuses someone who has left" do
    create(:employee_profile, user: user, date_of_exit: Date.current - 1)
    expect(errors_on_save(award)).to eq([ "Meera is not an active employee" ])
  end

  it "caches a saved certificate under its own key and renders a preview fresh, landscape, with the award's name" do
    keys = []
    HrLite.config.render_pdf = ->(template:, assigns:, cache_key:, options:) { (keys << [ cache_key, options[:orientation] ]) && "%PDF" }
    saved = award.tap(&:save!)
    saved.certificate_pdf
    expect(keys).to eq([ [ "hr_lite_award_v2/#{saved.id}/#{saved.updated_at.to_i}/Meera", "Landscape" ] ])

    wicked = Class.new { def pdf_from_string(html, orientation:, **) = html[/ROCKSTAR OF THE MONTH.*#{Date.current.strftime('%-d %B %Y')}/m] && "%PDF preview #{orientation}" }
    allow(HrLite::PdfRenderer).to receive(:wicked_pdf_class).and_return(wicked)
    expect(award(user: ravi, name: "Rockstar").certificate_pdf).to eq("%PDF preview Landscape")
    expect(keys.size).to eq(1)
  end
end
