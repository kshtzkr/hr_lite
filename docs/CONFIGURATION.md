# Configuration reference

Every `HrLite.configure` key, its default, and when to override it.

| Key | Default | Notes |
|---|---|---|
| `user_class` | `"User"` | Host user model name. Needs `id` + `email`; display name via the methods below. |
| `parent_controller` | `"ActionController::Base"` | Set to your `"ApplicationController"` so HR inherits auth/rate limits. Resolved once at boot — restart after changing. |
| `current_user_method` | `:current_user` | Called on the controller per request. |
| `authenticate_method` | `:authenticate_user!` | Any before_action-able method on the parent controller. |
| `admin_check` | `user.admin?` if defined | Operations tier: team attendance, regularization, leave decisions, overview board. Leadership implies admin. |
| `superadmin_emails` | `[]` | Money tier: salary structures, payroll, slips, appraisals, promotions. Empty = leadership keeps the money tier (pre-0.5.0). |
| `leadership_emails` | `[]` | THE governing list. Policy, offices, holidays, weekend setting, employee profiles, salary structures, payroll, appraisals, audit trail. |
| `display_name_method` | `:display_name` → `:name` → `:email` | First present value wins. |
| `employees_scope` | `user_klass.all` | Who HR tracks — override to exclude bots/service accounts. |
| `mentionable_users` | name/email `LIKE` on the user table | Backs the kudos @-autocomplete (`GET <mount>/users/search`). |
| `notify` | no-op | In-app bell hook: `->(user:, kind:, title:, body:, path:)`. `kind` is the event key; `path` is engine-relative. Exceptions are swallowed + logged. |
| `mailer_from` | `hr@example.com` | From-address for every HR email. |
| `public_url_base` | `nil` | e.g. `https://hr.example.com` — enables the "Open in HR" button in emails and backs `HrLite.public_url` / `HrLite.public_url?`. Unset = emails carry no links. Aliased as `mail_link_base` for pre-0.1.0 initializers. |
| `notification_matrix` | `Notifications::DEFAULT_MATRIX` | Per-event channel routing — see below. |
| `email_opt_out` | `nil` | `->(event, user) { ... }` — return true to skip the per-user email of that event for that user (a host's own notification preferences). Bells and leadership emails are not affected. |
| `leave_year_start_month` | `1` | First month of the leave year. `7` = July–June: balances, accrual, rollover, split rule and comp-off credits all follow it; schedule `LeaveYearRolloverJob` on that month's 1st. Entitlement always prorates from the joining date (≤ 15th counts that month). **Set once at install time** — balance rows are keyed by leave year, and changing the start month later reinterprets every stored balance. Validated 1..12 at assignment. |
| `slip_release_day` | `nil` | `10` = an employee sees a published slip from the 10th of the following month, and the "slip ready" bell/email waits until then (leadership still hears at publish). `nil` = on publish. Validated 1..28 at assignment. Needs an ActiveJob backend that runs scheduled jobs (Solid Queue, Sidekiq, GoodJob). |
| `self_regularization` | `nil` | Used by self-fix: `{ within_days: 2, per_week: 2 }` = an employee corrects their own missed punch up to 2 days after it, at most 2 a week. `nil` = only HR fixes it, via a regularization ticket. The nightly `AttendanceCloseJob` email says which applies. Validated at assignment (both positive integers). |
| `work_hours` | `nil` | `{ day: 8, probation_day: 9, week: 40 }` = a closed Mon–Fri punch under `day` hours (`probation_day` while `EmployeeProfile#on_probation?`) is closed as a half day by the nightly `AttendanceCloseJob`, and the employee fixes it with a reason-only regularization ticket (self-fix rules apply). Saturdays have no hours rule. Admin → Team attendance → Weekly hours flags anyone whose Mon–Fri total is under `week`, pro rata for holidays and full-day leave. Validated at assignment (all three positive numbers). |
| `attendance_slots` | `false` | `true` = check-in slots (09:00–10:30, checkout 8h30 later) with lock-on-save, late penalties added to the day's checkout (+30 per started half hour after 5 min grace; after 11:00 +1h on the next two working days; after 11:30 a half day; leaving early +30 the next working day) and HR late buffers (1–2h with a reason). |
| `office_geofence` | `false` | `true` = check-in decides the day's work mode: inside an active office radius (fix at least that precise) is In office; with WFH approved for today (dated request or permanent WFH) it must be within 500 m of any of the person's approved homes (the nearest becomes active), or the card asks "Is this your home location?" (yes saves it, up to 3 homes, fix good to 500 m) or the person checks in as Travelling; a home check-in that checks out away from every home must pick Travelling; every punch records office/home/travel, the matched home and metres to the nearest home; field staff may check in anywhere as Travelling or Client meeting with a purpose and place; anything else is refused. Also turns on work modes (status, timeline, team icons, HR Work modes board) and WFH locations. Offices live in Admin → Offices; schedule nothing extra — timed modes end through `WorkModeExpireJob` on the host's Active Job queue. |
| `calendar_events` | `nil` | `->(user, from, to) { [{ id:, title:, starts_at:, ends_at: }] }` — timed, accepted meetings overlapping the window. With `calendar_users`, Meeting mode follows the calendar. Schedule `HrLite::CalendarMeetingSyncJob` every few minutes, and call `HrLite::CalendarMeetingSyncJob.perform_later([user_id])` when the calendar provider reports a change. |
| `calendar_connection` | `nil` | `->(user) { { connected:, label:, connect_url:, disconnect_url: } }` — shows the one-click Connect Google Calendar button (or Connected + Disconnect) on the punch card. |
| `calendar_users` | `nil` | `-> { user_ids }` whose calendars are read. |
| `crm_search` | `nil` | `->(user, query) { [{ id:, label: }] }` — leads offered when linking a meeting or trip (the host decides who may see which). |
| `crm_find` | `nil` | `->(id) { { label:, url: } or nil }` — validates a picked lead and links it from the HR timeline. |
| `require_punch_location` | `false` | `true` = a punch with no GPS fix is refused ("Location is required…") instead of being recorded and flagged. |
| `render_pdf` | `nil` | `->(template:, assigns:, cache_key:, options: {})` returning PDF bytes. `options` are wkhtmltopdf's, passed only for a document with its own page (the award certificate: landscape, no margins); merge them over yours. Unset: built-in WickedPdf if the gem is present, else PDF is disabled with a flash. |
| `company` | `{name: "Company"}` | Lambda → `{name:, address:, logo_path:}` for slips/emails/shell brand. Optional `registrations: [["PAN", "…"], ["TAN", "…"]]` prints under the address on the payslip. Optional `certificate_logo_url:` (a white logo for the certificate's blue band; else the brand name as text) and `certificate_signatory: { name:, title:, signature_url: }` sign the award certificate; data: URIs need no network at render time. The certificate is set in Inter and FreeSerif: install both where wkhtmltopdf runs. |
| `time_zone` | `Asia/Kolkata` | Wraps every HR request (`Time.use_zone`). |
| `currency_symbol` | `₹` | Display only. |
| `on_designation_change` | no-op | `->(user, designation)` fired after every promotion/role change — mirror into your own user model here. Exceptions swallowed. |
| `onboard_user` | creates a record on `user_class` with whatever of name/email/password it supports | `->(name:, email:, password:)` returning a SAVED user. Called when leadership onboards someone (no self sign-up). |
| `offboard_user` | no-op | `->(user)` to revoke the person's access. The engine never deletes records (statutory retention); it only stamps the exit date. Exceptions logged. |
| `invite_url_for` | `nil` | `->(user)` returning an absolute set-your-password URL (e.g. a Devise reset link). When present, the welcome email carries it, so leadership never hands over a password. |
| `extra_stylesheets` | `[]` | Host stylesheets linked AFTER `hr_lite.css` — override the `--hrl-*` CSS variables to retheme. |
| `back_link` | `nil` | `{label:, url:}` nav escape hatch back to the host app. |

## Events and the notification matrix

`HrLite::Notifications.publish(event, ...)` routes each event through four
channels; the matrix row (host-overridable) is the on/off table:

| Event | bell | email | leadership email | leadership bell |
|---|---|---|---|---|
| `leave.requested` | admins | — | ✓ | ✓ |
| `leave.approved` / `leave.rejected` | requester | requester | ✓ | — |
| `leave.cancelled` | admins | — | ✓ | — |
| `attendance.flagged` | admins | — | — (daily digest) | — |
| `attendance.regularized` | employee | employee | ✓ | — |
| `attendance.missed_check_in` / `attendance.missed_check_out` / `attendance.short_day` (nightly `AttendanceCloseJob`) | employee | employee | — | — |
| `payroll.finalized` | — | — | ✓ | ✓ |
| `payroll.approval_needed` (first of two approvals given) | other approvers | other approvers | — | — |
| `payroll.overdue` (3rd-of-month job could not auto-approve) | approvers | approvers | — | — |
| `ca.flagged` (CA flags a slip or declaration) | approvers + payroll | approvers + payroll | — | — |
| `ca.reminder` (weekly in March) | CA reviewers | CA reviewers | — | — |
| `ca.overdue` (31 March) | approvers + payroll | approvers + payroll | — | — |
| `payroll.published` | each employee | each employee | ✓ | — |
| `kudos.mentioned` | mentioned | mentioned | — | — |
| `appraisal.shared` | employee | employee | ✓ | — |
| `promotion.recorded` | employee | employee | ✓ | ✓ |
| `pip.started` / `pip.closed` | employee | employee | — | — |
| `award.won` | winner | winner | — | — |
| `award.team_notice` ("X is Employee of the month", no citation) | whole team | whole team | — | — |
| `policy.changed` (every governing-tier mutation, with change diff) | — | — | ✓ | ✓ |
| `digest.daily` | — | — | ✓ | — |
| `leave.team_notice` (fired on approval — "X is on leave", no reason) | whole team | whole team | — | — |
| `comp_off.requested` | admins | — | ✓ | ✓ |
| `comp_off.approved` / `comp_off.rejected` | requester | requester | approved only | — |
| `comp_off.cancelled` | admins | — | ✓ | — |
| `regularization.requested` | admins | — | ✓ | — |
| `regularization.approved` / `regularization.rejected` | employee | employee | approved only | — |
| `regularization.cancelled` | admins | — | ✓ | — |
| `resignation.submitted` | admins | — | ✓ | ✓ |
| `resignation.accepted` | resigning employee | resigning employee | ✓ | — |
| `resignation.withdrawn` | admins | — | ✓ | — |
| `employee.onboarded` | new hire | new hire | ✓ | — |
| `payroll.draft_ready` (auto-draft job finished) | — | — | ✓ | ✓ |

To mute or add channels for one event:

```ruby
c.notification_matrix = HrLite::Notifications::DEFAULT_MATRIX.merge(
  "kudos.mentioned" => { bell: true, email: false, leadership_email: false, leadership_bell: false }
)
```

Leadership email fan-out is ONE message with every configured address in To:.
Encrypted attribute changes appear in diffs/audit rows as `[changed]` — never
plaintext.

## Access (how gating actually works)

Roles, not configuration. A grant is a permission KEY plus the SCOPE it
reaches — `self`, `team` (their reports) or `all`. See the README for the six
seeded roles and the permission list.

- **Reaching a screen** asks `hr_can?(key, scope:)`. The admin screens ask at
  `team`, which is what admits a Manager.
- **Reaching a row** asks `hr_reaches?(key, user)`, and lists are narrowed
  with `hr_scope(relation, key)`. A member action on a row outside the scope
  404s rather than 403s, so a stranger does not learn the person exists.
- **Self-service** screens are scoped to `current_user` regardless, so a new
  hire holding only Employee is never locked out.
- Every grant and assignment change lands in the append-only
  `hr_lite_audit_logs` trail.

### The retired tier lambdas

`admin_check`, `leadership_emails` and `superadmin_emails` governed access
before 0.6.0 (with `leadership_check` / `superadmin_check`, now deleted). Two of
them matched the user's `email` — mutable, host-owned and unverified.

**As of 0.8.0 they decide nothing.** They are read in exactly one place: the
0.6.0 upgrade migration, which derives role assignments from whatever a 0.5.x
host had configured. An install jumping several versions at once still needs
them present for that migration to have something to read, which is why they
were not deleted outright. Setting them on a current install has no effect.

