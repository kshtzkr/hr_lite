module HrLite
  module Admin
    # Awards of the month, quarter and year, under any name HR gives them, to
    # one or more winners. A new batch is previewed (nothing saved, nothing
    # queued), then sent exactly as previewed, once: the preview is sealed, and
    # Send claims its token.
    class AwardsController < LeadershipController
      SEAL_PURPOSE = "hr_lite.award_send".freeze
      CERTIFICATE_PURPOSE = "hr_lite.award_certificate".freeze

      before_action :set_award, only: %i[edit update]
      rescue_from ActiveSupport::MessageEncryptor::InvalidMessage, with: :expired
      helper_method :mail_preview, :certificate_preview, :certificate_link

      def index
        @awards = paginate(Award.includes(:user).recent_first)
      end

      def new
        @award = Award.new(kind: "month", period_start: Date.current)
        @user_ids = []
      end

      # The form posts here, and so does Edit on the preview, with the sealed
      # token in place of the fields.
      def preview
        build_awards(params[:token].present? ? unseal : form_fields)
        return render(:new) if params[:edit]
        return render(:new, status: :unprocessable_entity) if invalid_award

        @token = seal(shared_fields.merge("user_ids" => @user_ids, "nonce" => SecureRandom.uuid))
        @team = Award.team_for(@awards)
      end

      # The real PDF of one previewed winner's certificate, never stored. A GET,
      # like every other PDF link here, so a new tab or an app's web view opens it.
      def certificate
        build_awards(unseal(purpose: CERTIFICATE_PURPOSE))
        pdf = @award.certificate_pdf
        return head(:not_found) unless pdf

        send_data pdf, filename: @award.certificate_filename, type: "application/pdf", disposition: "inline"
      end

      # The batch row is the claim: a replay or a second click loses on its
      # unique token, creates nothing and announces nothing.
      def create
        build_awards(unseal)
        return redirect_to(admin_awards_path, notice: "Already sent.") if AwardBatch.exists?(token: @fields["nonce"])
        return render(:new, status: :unprocessable_entity) if invalid_award

        batch = AwardBatch.new(token: @fields["nonce"])
        Award.transaction do
          batch.save!
          @awards.each { |award| award.update!(batch: batch) }
        end
        AwardAnnounceJob.perform_later(batch.id)
        redirect_to admin_awards_path, notice: "Sent. #{Award.team_notice(@awards)[:title]}."
      # Lost a race: the same Send, or another award for one of these winners, committed first.
      rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
        redirect_to admin_awards_path, alert: "Nothing sent: this was sent already, or a winner already has an award for that period."
      end

      def edit; end

      # A new winner hears it, and so does the team, through the same outbox as a Send.
      # The batch is saved first: an unsaved one would save the award twice, and
      # the audit trail would see only the second, empty save.
      def update
        @award.assign_attributes(award_params)
        new_winner = @award.user_id_changed?
        saved = Award.transaction do
          @award.batch = AwardBatch.create!(token: SecureRandom.uuid) if new_winner
          @award.save || raise(ActiveRecord::Rollback)
        end
        return render(:edit, status: :unprocessable_entity) unless saved

        AwardAnnounceJob.perform_later(@award.batch_id) if new_winner
        redirect_to admin_awards_path, notice: "Award updated."
      end

      private

      def set_award = @award = Award.find(params[:id])
      def award_params = params.require(:award).permit(:user_id, :name, :kind, :period_start, :citation)
      def form_fields = params.require(:award).permit(:name, :kind, :period_start, :citation, user_ids: []).to_h

      # One unsaved award per picked winner; everything else is shared.
      def build_awards(fields)
        @fields = fields
        @user_ids = Array(fields["user_ids"]).compact_blank.map(&:to_i).uniq
        shared = fields.slice("name", "kind", "period_start", "citation").merge("created_by_id" => hr_current_user.id)
        @awards = (@user_ids.presence || [ nil ]).map { |user_id| Award.new(shared.merge("user_id" => user_id)) }
        @award = @awards.first
      end

      # The first award that fails, so the form shows its errors.
      def invalid_award
        invalid = @awards.find(&:invalid?)
        @award = invalid if invalid
      end

      def shared_fields
        { "name" => @award.name, "kind" => @award.kind, "period_start" => @award.period_start.iso8601, "citation" => @award.citation }
      end

      # What HR previewed, as Send and Edit receive it: only theirs, untouched, under an hour old.
      def seal(fields, purpose: SEAL_PURPOSE)
        sealer.encrypt_and_sign(fields.merge("issuer_id" => hr_current_user.id), expires_in: 1.hour, purpose: purpose)
      end

      def unseal(purpose: SEAL_PURPOSE)
        fields = sealer.decrypt_and_verify(params[:token].to_s, purpose: purpose)
        raise ActiveSupport::MessageEncryptor::InvalidMessage unless fields.is_a?(Hash) && fields["issuer_id"] == hr_current_user.id

        fields
      end

      def sealer
        ActiveSupport::MessageEncryptor.new(Rails.application.key_generator.generate_key(SEAL_PURPOSE, 32))
      end

      def expired
        redirect_to new_admin_award_path, alert: "That preview expired or was changed. Preview it again."
      end

      # The real emails and certificate page, for the preview's sandboxed frames.
      # Plain Strings: a render comes back html_safe, and srcdoc must be escaped.
      def mail_preview(to, notice)
        String.new(EventMailer.event(to: to, subject: notice[:title], heading: notice[:title], body: notice[:body], path: notice[:path])
                              .message.html_part.decoded)
      end

      def certificate_preview(award) = String.new(PdfRenderer.html(template: "hr_lite/awards/pdf", assigns: { award: award }))

      # The certificate carries no citation, so neither does its link.
      def certificate_link(award)
        token = seal(shared_fields.except("citation").merge("user_ids" => [ award.user_id ]), purpose: CERTIFICATE_PURPOSE)
        certificate_admin_awards_path(format: :pdf, token: token)
      end
    end
  end
end
