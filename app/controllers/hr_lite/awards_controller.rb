module HrLite
  # An award's certificate: its page, its PDF, and the public page a winner shares.
  class AwardsController < ApplicationController
    # WHY no login on :shared: the winner posts this link on LinkedIn. The
    # signed id in it opens that one certificate, which carries no citation.
    skip_before_action :hr_authenticate!, only: :shared
    skip_before_action HrLite.config.authenticate_method, only: :shared, raise: false

    # The winner's and HR's: a colleague sees who won on Home, not the certificate.
    def show
      @award = Award.find(params[:id])
      raise ActiveRecord::RecordNotFound unless @award.user_id == hr_current_user.id || hr_can?("profile.manage", scope: :all)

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
          pdf = @award.certificate_pdf
          next head(:not_found) unless pdf

          send_data pdf, filename: @award.certificate_filename, type: "application/pdf", disposition: "inline"
        end
      end
    end
  end
end
