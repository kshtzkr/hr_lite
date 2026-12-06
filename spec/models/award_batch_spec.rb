require "rails_helper"

# The outbox of one Send: each step goes out once, and a stalled batch is swept.
RSpec.describe HrLite::AwardBatch do
  include ActiveJob::TestHelper

  let(:meera) { create(:user, name: "Meera") }
  let(:ravi) { create(:user, name: "Ravi") }
  let!(:dev) { create(:user, name: "Dev") }
  let(:bells) { [] }
  let(:batch) do
    described_class.create!(token: "send-1").tap do |batch|
      [ meera, ravi ].each do |user|
        HrLite::Award.create!(user: user, name: "Rockstar", kind: "month", period_start: Date.new(2026, 12, 1), citation: "Shipped it", batch: batch)
      end
    end
  end

  before { HrLite.config.notify = ->(**kw) { bells << kw } }

  def told(kind) = bells.select { |bell| bell[:kind] == kind }

  it "tells each winner, then everyone else once, without the citation" do
    batch.announce

    expect(told("award.won").map { |bell| [ bell[:user], bell[:body] ] }).to contain_exactly([ meera, "Shipped it" ], [ ravi, "Shipped it" ])
    expect(told("award.team_notice")).to contain_exactly(
      include(user: dev, title: "Meera and Ravi are Rockstar of the month — December 2026", body: nil, path: "/")
    )
    expect(batch.reload).to have_attributes(winners_notified_at: be_present, team_notified_at: be_present, claimed_until: nil)
    expect { batch.announce }.not_to(change { bells.size })
  end

  it "stays quiet while another relay holds it" do
    batch.update_columns(claimed_until: 5.minutes.from_now)
    batch.announce
    expect(bells).to be_empty
  end

  it "does not tell the winners again when only the team step failed" do
    allow(HrLite::Award).to receive(:announce).and_raise("queue down")
    expect { batch.announce }.to raise_error("queue down")
    expect(batch.reload).to have_attributes(winners_notified_at: be_present, team_notified_at: nil, claimed_until: nil)

    allow(HrLite::Award).to receive(:announce).and_call_original
    batch.announce
    expect([ told("award.won").size, told("award.team_notice").size ]).to eq([ 2, 1 ])
  end

  it "is sent by the sweep when its own job never ran, and claimed once" do
    batch
    described_class.create!(token: "done", team_notified_at: Time.current)
    expect { described_class.transaction(requires_new: true) { described_class.create!(token: "send-1") } }
      .to raise_error(ActiveRecord::RecordNotUnique)

    travel 11.minutes do
      described_class.create!(token: "just-sent")
      HrLite::AwardAnnounceJob.perform_now
      expect(enqueued_jobs.map { |job| job[:args] }).to eq([ [ batch.id ] ])
      perform_enqueued_jobs
    end
    expect([ told("award.won").size, told("award.team_notice").size ]).to eq([ 2, 1 ])
  end
end
