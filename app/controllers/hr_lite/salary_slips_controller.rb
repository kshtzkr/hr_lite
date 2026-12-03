module HrLite
  # Employee surface: strictly own RELEASED slips — a foreign, unpublished
  # or not-yet-released id 404s through the scoped relation, never 403s.
  class SalarySlipsController < ApplicationController
    def index
      @slips = paginate(own_released.recent_first)
      # Structures show as soon as HR saves them; slip_release_day gates slips only.
      @upcoming, started = SalaryStructure.where(user_id: hr_current_user.id).order(:effective_from)
                                          .partition { |s| s.effective_from > Date.current }
      @structure = started.pop
      @past = started.reverse
    end

    def show
      @slip = own_released.find(params[:id])

      respond_to do |format|
        format.html
        format.pdf { send_slip_pdf(@slip, fallback: salary_slip_path(@slip)) }
      end
    end

    private

    def own_released
      SalarySlip.released.where(user_id: hr_current_user.id)
    end
  end
end
