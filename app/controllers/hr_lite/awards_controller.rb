module HrLite
  # An award's certificate: its page, its PDF, and the public page a winner shares.
  class AwardsController < ApplicationController
    # WHY no login on :shared: the winner posts this link on LinkedIn. The
    # signed id in it opens that one certificate, which carries no citation.
    skip_before_action :hr_authenticate!, only: :shared
    skip_before_action HrLite.config.authenticate_method, only: :shared, raise: false

    def show
      @award = Award.find(params[:id])
      @print_requested = HrRequest.open_requests.where(user_id: @award.user_id, subject: @award.print_subject).pick(:created_at)
      certificate
    end

    def shared
      @award = Award.find_signed(params[:token], purpose: :certificate) || raise(ActiveRecord::RecordNotFound)
      certificate(layout: "hr_lite/public")
    end

    private

    def certificate(layout: nil)
      respond_to do |format|
        format.html { render layout: layout if layout }
        format.pdf do
          name = HrLite.display_name(@award.user)
          pdf = PdfRenderer.render(template: "hr_lite/awards/pdf", assigns: { award: @award },
                                   cache_key: [ "hr_lite_award_v2", @award.id, @award.updated_at.to_i, name ].join("/"),
                                   options: { orientation: "Landscape", disable_smart_shrinking: true,
                                              margin: { top: 0, bottom: 0, left: 0, right: 0 } })
          next head(:not_found) unless pdf

          send_data pdf, filename: "#{@award.title.parameterize}-#{@award.period_start}.pdf",
                         type: "application/pdf", disposition: "inline"
        end
      end
    end
  end
end
