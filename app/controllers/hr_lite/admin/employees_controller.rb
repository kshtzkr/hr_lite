module HrLite
  module Admin
    # Employee HR profiles (leadership). Onboarding can create the login
    # itself (config.onboard_user); offboarding stamps the exit date and
    # revokes access (config.offboard_user) — nothing is ever deleted,
    # payroll history is a statutory record.
    class EmployeesController < LeadershipController
      def index
        @profiles = paginate(EmployeeProfile.includes(:user).order(:employee_code))
        # One pluck instead of an EXISTS query per employee.
        profiled = EmployeeProfile.pluck(:user_id).to_set
        @users_without_profile = HrLite.employees.reject { |u| profiled.include?(u.id) }
        @pending_resignations = Resignation.pending.includes(:user).recent_first
      end

      def show
        @profile = EmployeeProfile.includes(:user).find(params[:id])
        @structures = SalaryStructure.where(user_id: @profile.user_id).order(effective_from: :desc)
        @pending_resignation = Resignation.pending.find_by(user_id: @profile.user_id)
      end

      def new
        @profile = EmployeeProfile.new(user_id: params[:user_id], date_of_joining: Date.current)
      end

      def create
        new_login = params.dig(:employee_profile, :new_user_email).present?
        @profile = EmployeeProfile.new(profile_params)
        saved = false

        # One transaction: a profile that fails validation used to leave the
        # freshly-created login committed — a role-bearing account with no HR
        # profile, invisible on every HR screen.
        ActiveRecord::Base.transaction do
          if new_login
            user = HrLite.config.onboard_user.call(
              name: params.dig(:employee_profile, :new_user_name).to_s,
              email: params.dig(:employee_profile, :new_user_email).to_s.strip,
              password: params.dig(:employee_profile, :new_user_password).to_s
            )
            @profile.user_id = user.id
          end

          saved = @profile.save
          raise ActiveRecord::Rollback unless saved
        end

        if saved
          if new_login
            invite_url = HrLite.config.invite_url_for&.call(@profile.user)
            Notifications.publish(
              "employee.onboarded",
              title: "Welcome aboard — your HR account is ready",
              body: invite_url ? "Set your password with the button below, then sign in with your email."
                               : "Sign in with your email; your manager has your starting password.",
              path: "/",
              link_url: invite_url,
              bell_to: [ @profile.user ],
              email_to: [ @profile.user ]
            )
          end
          redirect_to admin_employee_path(@profile), notice: "Employee #{'onboarded' if new_login} profile created."
        else
          render :new, status: :unprocessable_entity
        end
      rescue ActiveRecord::RecordInvalid => e
        @profile.errors.add(:base, "Could not create the login: #{e.record.errors.full_messages.to_sentence}")
        render :new, status: :unprocessable_entity
      rescue ActiveRecord::RecordNotUnique
        @profile.errors.add(:base, "Could not create the login: that email already has an account")
        render :new, status: :unprocessable_entity
      end

      def edit
        @profile = others_profile
      end

      def update
        @profile = others_profile
        if @profile.update(update_profile_params)
          redirect_to admin_employee_path(@profile), notice: "Employee profile updated."
        else
          render :edit, status: :unprocessable_entity
        end
      end

      # Exit: stamps the date (attendance/payroll clip on it) and revokes
      # access via the host hook. Audited via the profile update.
      def offboard
        @profile = others_profile
        raise ActiveRecord::RecordNotFound if HrLite.outranked?(hr_current_user, @profile.user_id) # only an admin offboards an admin
        # `.to_date` on a raw param raises Date::Error and 500s; the
        # controller's own parser exists for exactly this.
        exit_date = params[:date_of_exit].present? ? parse_date_param(params[:date_of_exit]) : Date.current

        ActiveRecord::Base.transaction do
          @profile.update!(date_of_exit: exit_date)
          # HR, Finance, Leadership go with the job; Employee stays so the person still opens their slips.
          RoleAssignment.for_user(@profile.user).joins(:role).where.not(hr_lite_roles: { name: Role::EMPLOYEE }).destroy_all
        end
        # The last day has a list too — and it is the one that matters most,
        # since an unreturned laptop and un-revoked access both outlive the
        # employment.
        ChecklistItem.open_for!(@profile.user, kind: "offboarding", anchor_date: exit_date)
        done = "Offboarded — last day #{exit_date.strftime('%d %b %Y')}"
        begin
          HrLite.config.offboard_user.call(@profile.user)
        rescue => e
          Rails.logger.error("[hr_lite] offboard_user failed: #{e.class}: #{e.message}")
          return redirect_to admin_employee_path(@profile),
                             alert: "#{done}, but access was NOT revoked (#{e.message.truncate(120)}) — revoke the login by hand."
        end
        redirect_to admin_employee_path(@profile), notice: "#{done}, access revoked."
      rescue ActiveRecord::RecordInvalid => e
        redirect_to admin_employee_path(@profile), alert: e.record.errors.full_messages.to_sentence
      end

      private

      # Nobody but Super Admin edits or offboards their own record here (auto-approve would publish it).
      def others_profile = EmployeeProfile.find(params[:id]).tap { |p| raise ActiveRecord::RecordNotFound if p.user_id == hr_current_user.id && !hr_can?("role.manage", scope: :all) }

      def profile_params
        permitted = params.require(:employee_profile).permit(
          :user_id, :manager_id, :designation, :date_of_birth, :date_of_joining,
          :date_of_exit, :probation_until, :department, :work_location, :pan_number, :pf_uan, :esi_number,
          :bank_account_number, :bank_ifsc, :bank_name, :tax_regime, :declared_annual_deductions,
          :fy_opening_gross, :fy_opening_tds, :blood_group, :emergency_contact,
          :buffer_minutes, :buffer_reason, :buffer_note, :hours_allowance_minutes, :hours_allowance_reason, :permanent_wfh, :field_staff, :office_location_id
        )
        # These four move somebody's TDS: they take tax.manage, which profile.manage does not carry.
        hr_can?("tax.manage", scope: :all) ? permitted : permitted.except(:tax_regime, :declared_annual_deductions, :fy_opening_gross, :fy_opening_tds)
      end

      # user_id says WHOSE profile this is, and salary structures, appraisals
      # and slips all key off it independently. Repointing an existing profile
      # hands one person's PAN, bank details and pay history to another, so it
      # is a create-time field only.
      def update_profile_params
        profile_params.except(:user_id).merge(repeat_param)
      end

      # The shorter day's repeat (RepeatRule); absent when the form has no repeat fields.
      def repeat_param = params.key?(:repeat) ? { hours_allowance_repeat: RepeatRule.from_params(params[:repeat])&.to_s } : {}
    end
  end
end
