# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.77.7] - 2026-12-26

### Fixed
- The day-close job no longer stops at the first person whose day cannot be closed. That failure is recorded and listed on the HR overview under "Failed in the background", and everybody after them is closed as usual. Before, one invalid record left every later open punch open, and an open punch reads as a full paid day. A dropped connection or a deadlock still retries the whole job.
- A second check-in for the same person arriving in the same instant (a double tap, a network retry) could raise an error instead of answering "Already checked in". The day's record was never duplicated; only the second request failed.

## [0.77.6] - 2026-12-26

### Security
- The four tax inputs on the employee form (tax regime, declared deductions, and the gross and TDS already paid elsewhere this year) are shown to and accepted from `tax.manage` holders only. Leadership holds `profile.manage` and no tax permission, yet could change another person's TDS inputs and saw their previous-employer gross. HR, Finance and Super Admin are unchanged. A profile created without these fields takes the defaults: new regime, nothing paid elsewhere.

## [0.77.5] - 2026-12-26

### Fixed
- Two computes of the same payroll run at the same moment could leave it stuck in Processing with its payslips already computed. The second compute now waits for the first.

### Development
- The suite also runs on PostgreSQL in CI. `spec/postgres` holds the specs that need real row locks (two approvals, computes, punches or leave approvals at once); sqlite skips it. `pg` is in an optional Bundler group (`BUNDLE_WITH=postgres`), so a plain `bundle install` is unchanged.

## [0.77.4] - 2026-12-26

### Fixed
- Approving a payroll run compares its payslips with a fresh compute and refuses when they differ. Leave, attendance tickets, one-off items and claims already flagged a run that changed after compute; an HR attendance fix, a salary revision or a holiday did not, so the run could be approved and paid on the old numbers. The run now gets the warning "Pay inputs changed after compute — recompute", and the 3rd-of-month auto-approve waits for it as well. The comparison runs in a savepoint that is rolled back, and adds one compute to each approval (about 0.4 s for 54 people on a local PostgreSQL).

## [0.77.3] - 2026-12-26

### Fixed
- A payroll run that changed after compute (leave, an attendance fix, a one-off item or a claim) cannot be approved until it is recomputed. Before, a person could approve it anyway: a claim booked after compute was marked reimbursed though no payslip carried it, and a claim moved to the next month was paid by both months.
- Compute, approve, unlock and publish read the run again under its row lock. A second request that had loaded the run before it was published could recompute it back into review, or publish it twice.
- Changing a slip in review (unpaid days, TDS, deductions) clears the run's first approval, as recomputing does.
- Deleting a run that is not a draft was refused but still deleted every payslip in it, a published run's included. The refusal now runs first, and a payslip of a finalized or published run cannot be destroyed.

### Security
- Nobody but an admin (`role.manage` at `all`) can record, close or cancel a loan on their own pay. Finance gets a 404.
- Only an admin can offboard an admin. HR or Leadership offboarding the last `role.manage` holder left nobody able to manage roles.
- Somebody holding both HR and Finance can no longer edit or offboard their own profile: the exemption is `role.manage`, not `payroll.manage`.
- Nobody but an admin can accept their own resignation, resolve the accountant's flag on their own payslip or declaration, or record their own promotion, appraisal or improvement plan.

## [0.77.2] - 2026-12-23

### Security
- Nobody but an admin (`role.manage` at `all`, by default only Super Admin) can set their own salary structure, override their own salary slip, or add or remove their own one-off payroll items. HR and Finance get a 404.

## [0.77.1] - 2026-12-07

### Fixed
- Date, time, month and date-time fields stay inside their card on iOS Safari. iOS forces `box-sizing: content-box` on its native pickers, so `width: 100%` plus padding and border ran 24px past the card on every form (leave, regularization, comp-off, awards, payroll). They now set `appearance: none`. The iOS picker still opens, and Chrome draws them as before.

## [0.77.0] - 2026-12-06

### Added
- Awards take any name, up to 40 characters: "Rockstar of the Month", "Superstar of the Quarter". Existing awards are "Employee".
- A period can have several winners, picked together. A person still holds one award per kind and period: the unique index is now `[user_id, kind, period_start]`, replacing `[kind, period_start]`.
- Preview before Send. It shows each winner's own email, attachment name and certificate (sandboxed frames, plus Open PDF for the real file) and the notice everyone else gets, with how many people get it. Nothing is saved or queued until Send.
- Send happens once per preview. The preview is sealed (encrypted, signed, valid for an hour, bound to the HR user who made it) and Send claims its token in the new `hr_lite_award_batches` table. A replay or a second click creates and sends nothing.
- `HrLite::AwardAnnounceJob` sends a batch's notifications from its outbox row: the winners first, then the team, each step stamped. Run it every 10 minutes with no arguments as the sweep for a batch whose own job never ran.
- The certificate is the escapes.asia Best Employee design: a borderless landscape A4 with the award's name on the seal and in the title, the period, the issue date (the award's; today on a preview), and the company's logo and signatory from `company[:certificate_logo_url]` and `company[:certificate_signatory]`. Long names and titles shrink to stay on one line; a long award name takes two smaller lines on the seal.
- `HrLite::MailDeliveryJob`: HR emails retry SMTP and network timeouts (5 attempts) instead of failing.

### Changed
- One team notice per Send names every winner and goes to everyone except the winners. It links to Home.
- `award.won` and `award.team_notice` go out from the batch, never from a model callback. Changing the winner on edit still tells the new winner and the team. Editing the name, citation or period notifies nobody.
- Certificates open for the winner and for HR (`profile.manage` at `all`). A colleague gets a 404. The shared LinkedIn link is unchanged. Home and the timeline show the citation only to the winner, and on the timeline also to whoever `profile.manage` reaches.
- The certificate cache key is `hr_lite_award_v2`. A preview certificate has no cache key, so it is drawn by the built-in WickedPdf when the gem is loaded, with the same page options, not by a host `render_pdf` that caches by key.
- `render_pdf` hooks are passed `options:` (wkhtmltopdf's) when a document sets its own page. Slips pass none, so a slip-only hook is called as before.
- A `multiple` select with `data-hrl-filter` keeps every picked option while filtering, and a click toggles one option without Ctrl/⌘.
- Award screens and the Home card are titled "Awards".

### Upgrading
- Run the migrations, then schedule `HrLite::AwardAnnounceJob` every 10 minutes.
- Let your `render_pdf` hook take `options: {}` and merge them over its own wkhtmltopdf options. A hook without it raises on certificates, and winners are emailed without one.
- Install Inter and FreeSerif where wkhtmltopdf runs (Debian: `fonts-freefont-ttf`, and Inter's static TTFs in a fontconfig directory). Without them wkhtmltopdf substitutes whatever it finds (Helvetica on macOS) and the lines drift off the design.
- Set `certificate_logo_url` and `certificate_signatory` in `company`.
- If `email_opt_out` lets people mute `award.won`, switch that to `award.team_notice`: the winner's own email carries their certificate.

## [0.76.1] - 2026-12-03

### Fixed
- Payslip PDF: earnings and deductions sit side by side, and the title sits beside the company block, under wkhtmltopdf too. It stacked them because it does not lay out flex. Cache key is `hr_lite_slip_v6`.

## [0.76.0] - 2026-12-03

### Added
- Payslip preview: the admin slip page leads with the payslip itself and has a Download PDF button at any
  run status. Until the run is published the document says "Draft. Not yet published to the employee."
- `config.company` may return `registrations`, an ordered list of `[label, value]` (PAN, TAN, GSTIN…),
  printed under the company address.

### Changed
- The payslip's styles ship inside the payslip, so a host PDF layout renders it styled.
- Slip PDF cache key is `hr_lite_slip_v5` and also follows the user record and `config.company`.
- "Detail" on a payroll run row is now "Payslip".

### Changed

- **Whoever can run payroll approves and publishes a run in one step.** An approver who cannot run payroll still needs a second approval from one who can. Before, every run took two people.
- **Unpaid days are picked on a calendar.** A slip in review shows the month; tap a day and choose Paid, Unpaid: full day, Unpaid: first half or Unpaid: second half. Each day shows its choice and what attendance says. The payroll run links to it from each person's row and saving returns there. It replaces the "LOP days override" number box.
- **HR (payroll.approve) can correct a slip in review**, as whoever runs payroll can.

### Added

- **A run in review lists everyone it skipped** for want of a salary structure, each with a link to add one.
- **An employee's admin page has a Payslips card.** With no slip yet it says which month the first one is for and why.
- **"Fix an earlier month" on a payroll run.** Enter unpaid days and the month they belong to; the pay item is priced at that month's gross ÷ its days × the days. Arrears pays them back, Other deduction takes them. The paid month is not reopened.

One migration: `unpaid_days` on salary slips.

## [0.75.0] - 2026-12-03

### Added

- The winner's award email carries the certificate as a PDF attachment. Hosts with no PDF renderer send the email without it, and so does a render that fails.

No migrations.

## [0.74.0] - 2026-12-02

### Added

- **Payroll can leave a deduction off one person's slip for one month.** A slip in review has a tick box per deduction: unpaid leave days, PF, ESI, professional tax, other deductions, loan repayment and TDS. An unticked one is not taken, a recompute keeps it off, and the audit log names it. "Pay full salary" unticks them all. A skipped loan instalment stays owed. One migration: `skipped_deductions` on salary slips.

## [0.73.0] - 2026-12-02

### Added

- A one-off deduction's note shows under it on the payslip and in the PDF. Slips computed before this keep no note until recomputed.
- Each row of a payroll run links to that person's attendance for the month.

No migrations.

## [0.72.0] - 2026-12-02

### Added

- **An award has a certificate.** Home links each award to its page, which opens the certificate as a PDF. The winner's email links there too. The certificate carries the award, the period, the winner's name and the company; it does not print the citation.
- **The winner can share it on LinkedIn.** The link opens a public page for that one certificate, reached by a signed id, with no login. It needs `config.public_url_base`.
- **The winner can ask for a printed copy.** It is an Ask HR request in the new "Award certificate" category, so the people who answer requests get the bell and the email.
- **The whole team hears who won.** A new `award.team_notice` bells and emails every active employee but the winner, with a link to the certificate page and no citation. Hosts can mute either channel in the notification matrix.

No migrations.

## [0.71.1] - 2026-12-02

### Fixed

- The change table in a leadership email shows text as it was written, with its line breaks. It printed the quotes and a literal `\r\n`.
- An event email keeps the paragraphs of its body. A multi-line award citation arrived as one block.

No migrations.

## [0.71.0] - 2026-11-20

### Added

- `config.email_opt_out`: a host callable `->(event, user)` that skips the per-user email of an event for a user who does not want it. Bells and leadership emails are unchanged. No migrations.

## [0.70.1] - 2026-11-16

Layout fixes from an audit of every screen at 360px and 1440px. No migrations.

- **The More sheet names every tab.** The line under each place was cut with "…" on a phone. It now wraps.
- **A tick box's whole row takes the tap.** Where the label sits beside the box, a tap just off the 18px box did nothing. The label's tap area now covers the row.
- **Number columns have their heading over the numbers** on twelve tables (payroll runs, loans, leave types, tax overview and others). The heading was left-aligned over right-aligned figures.
- **The "‹" and "›" pager arrows are 44px wide** on work time and a person's summary. They were 38 to 41px, depending on the font.
- **Buttons on one line share a height**: Edit beside an open "More actions" on an employee, and Edit beside Share on a draft appraisal.
- **The weekday boxes of a shorter-day rule line up.** The first sat 4px above the rest.
- The new-employee picker's blank option reads "— new person, below —", which fits a phone.

## [0.70.0] - 2026-11-16

Five permissions on the Roles screen are now checked. One data migration.

- **Each screen asks for its own permission.** The audit trail needs "Read the audit trail" (`audit.view`); pay and appraisal rows in it need `audit.view_money`; HR settings, office locations and expense categories need `settings.manage`; accepting a resignation needs `resignation.manage`; putting an approved claim on payroll needs `expense.reimburse`. Before, these boxes did nothing: the screens opened on `profile.manage`, `payroll.manage` or `expense.approve`.
- **Nobody loses access on upgrade.** The migration gives every role the new permission wherever it holds the one that opened the screen before. Untick a box on the Roles screen to take a screen away from a role.
- A role that held `audit.view` without `profile.manage` (seeded Finance) can now open the audit trail by its address; the menu link still shows for leadership only.

## [0.69.1] - 2026-11-10

HR (and admins) can record leave on any working day. No migrations.

- **"Record leave" no longer refuses a checked-in day.** HR recording full-day leave for someone who checked in got "Attendance is marked in this period" and nothing was saved. It now saves and is approved as usual; the day shows and pays as leave, which already outranks a punch.
- **…nor caps it at penalty-held days.** Leave HR records is no longer limited to the balance left after penalty holds ("you can apply for at most N days"); anything past the balance is loss of pay, as before. Comp-off still needs its credit, because it has no loss of pay.
- Unchanged: an employee applying for themselves still meets both checks, and nobody can record leave on days that are all weekly offs or holidays, or over leave already recorded.

## [0.69.0] - 2026-11-09

HR and leadership make or remove a holiday from the company calendar. No migrations.

- **Tap a day on the company calendar to make it a holiday for every office, or remove one.** People with `profile.manage` at `all` scope (HR, Leadership and Super Admin by default) get a link on each day of `/calendar`. It opens a panel under the grid: a Name field and "Make holiday" when the day has no all-office holiday, or "Remove holiday" (it asks first) when the day has one today or later. A past one shows its name only, because removing it would turn the day off into an absence for everyone who stayed home. Both buttons go through `Admin::HolidaysController#create` and `#destroy` with its existing permission, and come back to that calendar month. Holidays made here are all-office and not optional; office-only and optional ones stay on Admin → Holidays. Everyone else sees the calendar as before.
- **A new all-office holiday removes that day's attendance penalties.** When `#create` saves a non-optional holiday for every office, the active penalties whose attendance record falls on that date get `removed_at`, `removed_by` and the reason "Holiday declared: <name>", in one update and with no notification per row. No penalty row is deleted. Putting a penalty back when the holiday is removed again is not done.
- **Removing a holiday tells the same people that adding it does**, by bell and email: "Holiday removed: <name> on <date>. It is a working day."

## [0.68.1] - 2026-11-08

A late check-in no longer takes a second. No migrations.

- **Leadership is not told each time the system adds an attendance penalty.** Every late check-in created 1 to 3 penalty rows, and each one emailed leadership and rang a bell for every leadership user (about 18 live notifications per penalty). That made a late check-in take up to 1.2 s. The audit log row is still written, and an HR removal still notifies leadership.

## [0.68.0] - 2026-11-07

HR takes a day out of leave when the person came in. No migrations.

- **"Take <day> out of leave" on the attendance Fix panel.** When someone checks in on a day of approved full-day leave, HR (or an admin) opens that day's Fix panel, gives a reason and takes the day out. A one-day leave is cancelled; a longer one shrinks, or splits in two around a middle day, with its paid days going to the earlier part first. The day goes back to the balance, a `leave.day_cancelled` audit row is written, a computed payroll run is flagged for recompute, and the employee is told. Leave an admin approved can only be changed by an admin (0.67.0).

## [0.67.0] - 2026-11-07

An admin's decision stands over HR. No migrations.

- **HR cannot change what an admin decided; an admin can change anything.** "Admin" is anyone holding `role.manage` (Super Admin by default). HR overrides the system as before, but is refused with "An admin decided this. Only an admin can change it." when the thing was last set by an admin: a work mode an admin set (same layer), leave an admin approved (cancel and fix), a WFH request an admin decided, and a punch an admin fixed. The admin is never refused, including over HR's own change. Who decided is read from the existing `set_by_id` / `decided_by_id` / `regularized_by_id`, so nothing is stored twice.

## [0.66.0] - 2026-11-07

Saturday can be a work-from-home day for everyone. No migrations.

- **`config.wfh_weekdays`** (e.g. `[ 6 ]` for Saturday, default `[]`) makes those weekdays count as approved WFH for every employee, like permanent WFH: an off-site check-in is accepted at their home location instead of being refused, and the WFH work mode can be picked. A check-in inside an office radius is still In office that day. Other days are unchanged: off-site needs an approved WFH request.

## [0.65.1] - 2026-11-03

- **Salary structures card has its own "Add salary structure" button.** It used to hide inside the employee's "More actions" menu, so the empty card ("payroll will skip this employee") gave no way to add one. More actions now holds only appraisal, designation change and PIP.

## [0.65.0] - 2026-10-28

Expense claims have categories to pick from. No migrations.

- **`hr_lite:seed` adds 15 travel-company expense categories** (local conveyance, flights and trains, hotel stay, meals, client meetings, site inspections, visa fees, fuel and tolls, airport transfers, phone, courier, printing, trade fairs, tips, Other) when the table is empty. The "What kind of expense" picker was blank on installs nobody had configured. Every category needs a receipt except tips; "Other" uses the required "What it was for" note. An install that already has categories is left alone.

## [0.64.2] - 2026-10-24

Leadership's leave-decision emails open the leave. No migrations.

- **"Leave approved/rejected" emails to leadership linked to the employee's own page** (`/leave_requests/:id`), which 404s for anyone else. Leadership's copy now names the employee and links to `/admin/leave_requests/:id`. The employee's email is unchanged.

## [0.64.1] - 2026-10-23

Interview slots hand out 30-minute turns. No migrations.

- **Up to 4 people per 2-hour slot, a 30-minute turn each.** Turns go in booking order: the 1st at the slot's start, the 2nd 30 minutes later, and so on. A full slot disappears from the form, and a day with no free slots says "Fully booked". A late fifth booking is refused with "Someone just booked that slot".
- **Everyone sees the turn.** The candidate's thank-you page shows their interview time. HR's candidate page shows it, and "Schedule round N" is prefilled with that start time, so HR never retypes it. Turns are worked out from booking order and never stored.
- **No email box on the reply page.** Each link already identifies its candidate, and the page still says "This form is for <name>".

## [0.64.0] - 2026-10-22

Decision emails. One migration: `purpose` on hiring templates.

- **Selected, Rejected and On hold each send a saved email.** The first time a button is used with no email set, HR is taken to write it, with Write with AI on hand. Then they return to the candidate and click again. After that, every click moves the stage and sends that email through the HR person's own Gmail, once per candidate. Decisions are refused while the mailbox is not connected.
- **Decision emails can be edited, never deleted.** There is one per decision, and the purpose never changes. The templates page lists them first, flagging any that are not set.

## [0.63.1] - 2026-10-22

A reply link can only be answered by the candidate it belongs to. No migrations.

- **Previews never show a real reply link.** The template preview and the send-confirm check render "[Name's round N link]" instead, so HR can no longer open a previewed candidate's link and answer as them. A real link is made only when an email is actually sent.
- **The reply page names its owner and checks their email.** It says "This form is for <full name>" and asks for the email the link was sent to. A different email is refused and nothing is saved.

## [0.63.0] - 2026-10-22

Every penalty row now says why it exists. No migrations.

- **Penalty cause, behind an "i".** Tap a row in "Penalties in <month>" (or its "i") to see the day and punch that caused it and what it adds to the day it sits on, e.g. "You checked in at 19:39 on Mon 19 Oct, after 11:00, so +1h goes on your next 2 working days. So Thu 22 Oct needs 60 min more before checkout." A carried penalty (late after 11:00, or left early) used to show only the day it landed on, so it read as a penalty for a day the person was on time.
- **How to avoid or clear them.** The Penalty hours card adds: check in by your slot and stay until the required checkout; if a punch was wrong, fix that day and ask HR to remove the penalties it caused.

## [0.62.0] - 2026-10-22

Hiring replies per round, an AI draft button and the sender's signature. Two migrations: a new `hr_lite_hiring_replies` table, and `allow_sunday` on campaigns.

- **Reply links per round.** `@round1_link`, `@round2_link` and `@round3_link` each open the candidate's own `/apply/:token` page for that round, with no login, one reply per link. Every round asks for one of the next ten interview days and one 2-hour slot (10–12, 12–2, 2–4, 4–6, 6–8; at most 4 candidates per slot per day), plus an optional alternate phone. Round 1 also asks for interest, joining time and four yes/no questions. Round 2 asks for a CV and photo ID. Round 3 collects the joining details: marksheets, an Aadhaar number and card, and a PAN number and card. A candidate without a PAN can tick "I don't have a PAN yet", and HR sees "PAN pending". Salary slips for the last 3 months are optional; a fresher ticks "I have no salary slips". A consent box is required. Documents must be PDF, JPG or PNG, checked from the file's bytes, at most 5 MB each. They are encrypted before they reach storage, so a leaked blob is unreadable, and HR downloads them only through an audit-logged route that decrypts them. Aadhaar and PAN numbers are encrypted. HR sees them masked (XXXX XXXX 1234, XXXXX1234X), and "Show full" is an audit-logged POST that shows the number once. Sunday is off unless the campaign ticks "Allow Sunday interviews". A reply moves round 1 candidates to interested or not interested, goes on the timeline, notifies the HR sender, and prefills "Schedule round N". The campaign page shows linked count tiles: invited, replied, interested, and booked for rounds 1, 2 and 3.
- **Write with AI** on the template form, when the host adds `config.hiring.draft_email(text:, placeholders:)`. It rewrites what HR typed into a template name (if empty), subject and message that use only known @fields, and saves nothing. Output with an unknown field is refused. It is limited to 20 drafts an hour per person and is audit-logged. It posts the same form with `ai=1`, because `formaction` would break per-form CSRF tokens.
- **Signature preview.** The template preview shows `config.hiring.signature` (sanitized) when the host provides it.
- **Select all ticks the rows.** "All N in this filter" now ticks and unticks every row, through `select_all.js`.

## [0.61.0] - 2026-10-21

Hiring panel. Six migrations: five new tables and one that grants `hiring.manage` to HR, Leadership and Super Admin and seeds the first outreach email.

- **Campaigns.** One per opening. Position, programme, stipend, CTC, location and schedule live on the campaign and fill the email's @placeholders.
- **Sheet import with a preview.** Headers are matched through an alias list after case-folding and dropping punctuation, so each university's spelling works. Unknown columns are kept as extra data and usable as @placeholders. Two columns claiming one field wait for HR to pick one. Every skipped row says why, a repeat upload updates instead of duplicating, and nothing is saved before confirm. Phone and date of birth are encrypted. `config.read_sheet` reads the file (default: .csv only).
- **Bulk email from one mailbox.** A confirm page names everyone left out (already sent, or a placeholder empty or unknown). One spaced job per recipient goes through `config.hiring.send_email`, and a unique index plus a claimed row stop double sends. An answer that never came is marked for a person to check, never resent. Sends are limited to ten an hour per person.
- **Pipeline and timeline.** The stages are imported, invited, interested, not interested, interview (round N), selected, rejected and on hold. Moves the pipeline does not allow are refused, a rejection needs a listed reason, and every change goes on the candidate's timeline with who made it.
- **Interview invites.** Rounds go on the hiring mailbox's Google Calendar through `config.hiring`, with reschedule and cancel. Each round is its own row.

## [0.60.0] - 2026-10-21

Background failures reach a person. No migrations.

- **"Failed in the background" card on the HR overview.** A failed event email, leadership email or bell, host notify hook, WFH or work-location notice, audit row, onboarding checklist or calendar read used to write only a log line. Each is now recorded once in the audit trail (`failure.<event>`, with the error class, a 200-character message and the affected user) through `HrLite.record_failure`, and the ten most recent show on the overview to anyone who can open the audit trail. Money-tier subjects stay superadmin-only, as on the audit trail.

## [0.59.0] - 2026-10-21

No silent failures where a person is waiting on the answer. No migrations. Audit: `docs/audits/silent_failures.md`.

- **Decisions say why they failed.** 24 admin and employee actions answered every failed save with a stock line such as "Only pending requests can be decided." They now show the record's own reason, and keep the stock line for the genuine not-pending case.
- **Offboarding no longer claims access was revoked when it was not.** A failing `offboard_user` hook (offboard, or accepting a resignation on its last day) or `on_designation_change` hook now shows an alert with the cause and what to do by hand.
- **Search, live tax, lead search and @mentions say when they could not load.** They no longer look like "no results" or show a stale figure. An unreadable ID-card photo (HEIC on desktop) now says so.

## [0.58.0] - 2026-10-21

Leave and birthdays for the whole team, Keka-style. No migrations. Hosts schedule `HrLite::TeamNoticesJob` daily at 10am.

- **Pending leave shows on Home.** "On leave this week" lists pending requests too, tagged "Pending approval". Approval is management's decision, not a reason to hide the leave.
- **10am "On leave today" email** to every current employee: name and dates, never the leave type. No one out, no email.
- **10am "Birthdays today" email**, same rules. A 29 Feb birthday falls on 28 Feb outside leap years.
- **Birthdays this week** card on Home, Monday to Sunday, today marked.

## [0.57.1] - 2026-10-19

Forms in the host's iOS and Android staff apps (D24). No migrations.

- **A save shows its confirmation again.** Native pages reload on every Turbo visit, and the page Turbo fetched and threw away used to spend the flash. A GET fetched by Turbo in the app now keeps it for the reload.
- **A refused form keeps its errors and what was typed.** A 422 used to be discarded and the form reloaded blank. It is now drawn in place (with `turbo-cache-control: no-cache`), and the next visit reloads as before.
- Browsers are unchanged: they never load Turbo.

## [0.57.0] - 2026-10-19

No migration.

- **Why a day is Absent.** A refused check-in or check-out is now saved with its reason, and the person's attendance summary lists it under that day, for example "Check-in tried 10:09 — refused: You are not within the office location…". When the phone holds a tap because location is blocked or not found, the browser tells the server, and the day shows "Location not picked up on the phone (denied)". A past Absent day with no tries says "No check-in tried". Days before the first refusal was ever saved show neither line, because there is no record to go on. The rows are `attendance.punch_refused` entries in the audit trail.

## [0.56.0] - 2026-10-17

Owner decisions on the HRMS audit (#133–#138). **Two migrations**: the host runs `bin/rails db:migrate` and refreshes `db/schema.rb`.

- **Claims paid with payroll** (FB-5). "Pay with payroll" books an approved claim to a month. The claim is added to that month's slip as a reimbursement line. It is outside gross, so PF, ESI, PT and TDS do not change. Publishing the run marks the claim reimbursed. Booking or moving a claim after compute blocks the run until it is recomputed. A month whose run is finalized or published is refused. Claims marked reimbursed before this release are not picked up again.
- **Loan instalments never take more than the month's pay** (FB-4). The deduction is capped at what is left after every other deduction. Only the amount taken is booked, the rest stays owed, and the run shows a warning naming the person.
- **Re-enrol in a benefit after cover ends** (FB-17). The unique index on enrolments now covers only open rows (`ended_on IS NULL`), and the validation matches it. A new index on `work_mode_events.attendance_record_id` (PF-14).
- **Super Admin may change their own record** (SE-1). The edit is audited. HR and Leadership still cannot edit their own pay, profile or exit.
- **Menu** (NV-2): Tax checks, Team loans and Team benefits move from Pay to Admin.
- **Phone**: the Team loans and person-documents "Open" links are 44 px buttons.

## [0.55.0] - 2026-10-17

The second pass of the HRMS audit of 0.54.0 covers bugs, security, performance and the remaining screen fixes (#115–#131). No migrations.

- **Payroll compute runs in a background job** (`HrLite::PayrollComputeJob`, default queue).
  - The run page shows "Computing…" and refreshes until the run reaches review.
  - A failed compute leaves the run as it was and adds a run warning, not an error page.
  - Hosts need a running ActiveJob backend.
- **Money**
  - A run computed before a leave decision, a day fix or a one-off item change now needs a recompute before it can be approved or published.
  - "Record and verify" refuses blank verified amounts.
  - Once an employee submits a tax declaration, they can no longer edit it.
  - HR's verified amounts need a submitted declaration, and each change writes an audit row.
  - Claims and help-desk tickets refuse decisions in the wrong state.
  - "1,200" or "1,50,000" in a money field saves instead of failing.
  - An employee can open only the current or the previous financial year's declaration.
  - The tax panel labels its gross "before unpaid days".
- **Leave and attendance**
  - Deciding a leave or a claim outside its approval flow settles the flow's other rows.
  - The late ladder skips weekly offs, holidays and half-day leave.
  - HR attendance fixes refuse future dates, times that fall on another day, and approved full-day leave.
  - Optional holidays are no longer shaded as days off.
  - A request warns when it and the other pending ones go past the balance.
  - First-half and second-half leave on the same date no longer clash.
  - The approver sees the balance as of the leave date.
  - Inbox › All lists a flow leave once.
  - The company-wide leave notice no longer names the leave type.
  - Submit buttons lock after the first press.
- **Security and audit**
  - HR cannot edit their own profile or salary, or offboard themselves. The pages return 404 and the buttons are hidden.
  - Tax-proof links expire after 5 minutes and ID-card photo links after an hour.
  - These now write audit rows: role permission changes, comp-off approvals, resignations, and payroll run create and delete.
  - Audit rows redact date of birth and help-desk text.
  - "Aadhaar" and "PAN" uploads reach the money tier whatever their case.
  - Kudos mentions reach employees only.
  - Offboarding removes the person's HR role assignments.
- **Inbox**
  - Your own requests on a person's week open your own pages.
  - Claim rows name the type, amount and date.
  - Pending resignations are an Inbox queue and count in "N requests waiting".
  - "One-off items" shows only to those who can run payroll.
- **Screens**
  - Leave forms say what is wrong, and decision pages ask before acting.
  - Payslips, tax working, tax states and loan facts read in words and whole days.
  - Admin settings, roles (permission groups fold), policies, holidays and the audit trail fit a phone. Page views are hidden from the audit trail by default.
  - "Fix a day" is the one name for attendance fixes.
  - Compute leads a draft run, and the rate card in force is marked.
  - Home shows this week's leave from today, and reports have month arrows.
  - Person pages link back, and the employee form is grouped.
  - People › "My team" is "Team board".
  - Inbox › WFH puts Give WFH before a folded filter.
  - Search has a visible Close.
  - Button borders meet 3:1 contrast, and the sides clear the notch.
  - List links are 44 px buttons, the help-desk pick starts blank, and work-time bars sit further apart.
- **Performance**
  - Leave-balance grids, the report and the chips count each balance once.
  - A leave notice reads every recipient's do-not-disturb in one query.
  - A person's month, the work-time report and the payroll register each load in one query instead of one per day or slip.
  - The overview drops an unused count.

## [0.54.0] - 2026-10-17

Fixes from the HRMS UI/UX audit of 0.52.0. No migrations.

- Approvals: Home, the HR overview and the Inbox badge show one count. Decision lists leave out your own requests, which used to open a blank 404. "Review requests" opens Inbox › All, and each row there names the request ("Sick leave, 30 Oct (half day) · 0.5 days") and opens it. Home locations opens on Pending. Every reject reason is required before the form submits.
- Confirms before one-way actions: resigning, accepting a resignation, saving a PIP, giving someone a role (the picker now starts blank and filters by name), changing a role's permissions, publishing a policy ("Publish and notify 4 people by email?"), recomputing a run that has an approval, approving past blocking warnings, ending health cover, and accepting all tax claims (names the claims without proof).
- Money: payroll run totals no longer wrap mid-number on a phone. "Employer cost" reads "Employer contributions". The payslip spells the paise its figure shows. The earnings table stacks on phones. Tax-working amounts stay on one line. My loans totals active loans only. Leave chips show days pending.
- Phones: tab-row links, list Edit/Open links and the fix-a-punch links are 44px targets. Work-time chart labels are readable at any range. The tax-slab editor is a labelled three-column grid. The bulk holiday box has a label. Employee pickers on pay items, loans and benefits start blank, are required and filter by name.
- Attendance: the check-in card says "Check in by 10:05" and what lateness costs. A day counts its penalty minutes when deciding whether it was short, so the card no longer says "day done" under "short by 20m". The status picker offers word quick picks instead of emoji. Team attendance shows leave, holidays and weekly offs instead of "No punch".
- Tax and rate cards: "Record and verify" saves the amounts on screen before verifying. A new financial year defaults to 1 April. Shipped rate cards still count as verified, but the sign-off reads "Shipped defaults, not checked by a person".
- Admin: approvers can open a claim's receipt (permission-checked, audited, 5-minute link). Working-day settings have their own HR settings tab. New run shows only to those who can run payroll.
- Branding: HR emails show `company[:email_logo_url]` as an image and a "Questions:" line from `phone`, `email` and `website`. The slip PDF prints the same contact line, and its cache key is versioned so cached slips are re-rendered. Hosts pass the new keys in `config.company`; without `email_logo_url` an email has no logo image, as before.

## [0.53.0] - 2026-10-16

- HR runs inside the host's iOS and Android staff apps: pages opened by a Hotwire Native shell load Turbo (vendored 8.0.23) with `turbo-visit-control: reload`, so every visit is a full page load and the engine's plain scripts run exactly as in a browser. Browsers still get no Turbo. `config.native_app = ->(request) { … }` lets the host say which requests are its app; the default matches the Hotwire Native user agent.

## [0.52.0] - 2026-10-16

- HR uploads documents for an employee: the person's Documents page (HR → People → a person → Documents) now has "Upload a document", the same form as My documents. Only company-wide profile managers (HR, admin) see it, and never on their own record. The document belongs to the employee, records who uploaded it, and its visibility still follows its category (an Aadhaar, PAN, passport or bank document stays with the money tier).
- Download links now expire after 5 minutes. Before, the file link behind "Open" never expired, so anyone holding a copied link could fetch the scan without signing in. Every download is still permission-checked and audited first.

## [0.51.1] - 2026-10-16

- No "Check in again" once the day is worked in full: after checking out with the person's day done (HR's 8h 30m, less any shorter day), the button is gone and the card reads "Your day is done: 8h 45m worked." The server refuses a check-in again too. A short day still offers it as before.

## [0.51.0] - 2026-10-16

- Shorter day on a repeat: HR or admin give a person 30, 60 or 90 minutes off the working day (so 7h at the least) on a pattern set like a calendar's custom repeat: every N days, every N weeks on chosen weekdays, or every N months on the start's date, from a start date, ending never, on a date, or after N times. No repeat means every day, as before.
- Set it on the person's This week screen (Shorter day card) or on their employee profile; both edit the same fields. The card shows the pattern to anyone who can open the screen. The form and the reason show only to those who manage profiles company-wide, and never on your own record.
- The day's required hours, the short-day check and the "Your day" badge follow the pattern, and This week marks each day it covers with "Day 7h 00m".
- Migration: `hr_lite_employee_profiles.hours_allowance_repeat` (string). Hosts rebuild their schema on the bump.

## [0.50.0] - 2026-10-16

- Global search: one box for screens and people. It opens with ⌘K or Ctrl+K anywhere, from **Search** at the top of the sidebar, or from **Search** in the phone's More sheet. Typing (2 letters or more) lists matching screens and people; arrows move, Enter opens, and Escape closes. With JavaScript off, Search opens the `/search` page.
- Screens come from the menu's own gates, so a person only finds what they can already open. A screen matches on its place, its tab and its paths ("wfh" finds My attendance through `/wfh_requests`), plus a few everyday words such as "payslip" or "penalty".
- People are listed only for those with a team screen, and only people whose attendance they may open: a manager finds their team, HR finds everyone, and an employee finds no one. Search covers name, email and employee code. A person opens on their This week screen. A page outside someone's reach still answers "not allowed", exactly as before.
- The endpoint has a named rate limit (60 a minute per person).

## [0.49.0] - 2026-10-16

- "This week": one screen per employee for HR, admin and managers. It's the first tab in the person's tabs, at `/admin/attendances/:user_id/summary`. Day, Week (the default) or Month, with ‹ › and a "Go to date" calendar. It shows:
  - every day's status, check-in and check-out (all punches when there was more than one pair), hours worked, penalty minutes and flags
  - every request in the period: leave, comp-off, WFH, attendance fixes, expense claims and uploaded documents, each with its status and an "Open" link to where it's decided
  - leave balances, with any days held for penalties
  - the penalty-hours section, with Remove hours for those who may manage the person
- Each past or current day has a "Fix" button that goes straight to that day's Fix card, including reset and penalties.
- Access is unchanged. The screen needs attendance.view for the person; a manager sees only their team. Each request type shows only if the viewer may open that type's own page for this person: leave and comp-off need leave.view, WFH and fixes need attendance.view, claims need expense.approve, documents need document.view. So HR, which can't approve claims, sees no claims here. Fix and Remove hours need attendance.manage, and never for your own record.

## [0.48.2] - 2026-10-16

- Breaks count as working time. The standard day is 8h 30m including its break, but My work time (and HR's work time report) showed "Working time 8h 00m" for a full 8h 30m shift, because lunch and short breaks were left out. The KPI now reads "Working time (breaks included)" (8h 30m for that shift), and breaks show as "Of which breaks". The daily table's columns are "Working (breaks incl.)" and "Of which breaks". Only the display changed: attendance, penalties, half day and pay already used check-in to check-out.

## [0.48.1] - 2026-10-16

- A choice the punch needs can't be missed on a phone any more. Examples: "Is this your home location?" (Yes, save it / No, I am travelling) and "I am travelling — check out here". The choice sits in the red box, and the page scrolls it to the middle of the screen when the card loads. If the button is tapped without a choice, the page scrolls back to it (the browser's own "select an option" note still shows). Checked at 360 px: the box comes into view, the check-out is held until it's ticked, then it goes through.

## [0.48.0] - 2026-10-16

- When location is blocked, the punch card's message ("Location is blocked. To allow it:") and its steps now show in a red box instead of small grey text. The box clears on the next try.
- New iPhone steps. Location Services can be on while Safari is still blocked, so the steps now cover all three settings: turn on Location Services; on that screen set Safari Websites (or Chrome, Firefox, Edge) to While Using the App; and for Safari, set Settings → Apps → Safari → Location to Allow (or Ask). Then reload. From the Home Screen app, close and reopen it instead. Checked in the iOS 26 Simulator: tapping Check in and choosing Don't Allow shows these steps in red.

## [0.47.0] - 2026-10-16

- Penalty hours build up and limit leave. A person's attendance penalties (late, after 11:00, short day) add up with no yearly reset until HR removes them. Every 5 hours holds half a day and 10 hours a full day, the same for everyone: 100h = 10 days.
- In Settings, HR picks "Penalties come off" a leave type (for example Earned leave); with no type picked, penalties limit nothing. The balance itself is not cut: 12 stays 12. You can apply for at most 12 − 10 = 2 days, rounded down to half days. Past that, the request is refused: "For these dates you can apply for at most 2 days of Earned leave — 10 days held for penalties". Other leave types keep today's rule, where days past the balance are unpaid.
- A "Penalty hours" section on the employee's Attendance page, and on HR's page for that person, shows the hours held, the days they hold, and every HR removal (hours, who, when, reason). HR can remove any number of hours with a required reason: remove 50 of 100 and 50 stay, or remove all of it to settle to 0. The employee gets a bell and an email, and the audit log records it. Removing a single penalty works as before.
- HR's team attendance view shows "Penalties 100h 00m · 10 days" on each person who has any, linking to their section.
- "Held for penalties" and "You can apply" show on the employee's balances page, the leave chips, the apply form (with today's limit) and HR's balances grid.
- Migrations: `hr_lite_settings.penalty_leave_type_id` and `hr_lite_penalty_removals`.

## [0.46.0] - 2026-10-15

- Every check-in and check-out is kept. Checking in again, a repeat check-out and an HR reset used to overwrite the day's check-out, including its time and GPS. Now each punch is saved as its own row: time, GPS, accuracy, place and distance from home. Those rows are never edited or deleted, and saving a change to one raises an error. When a day has more than one in/out pair, "All punches: In 09:30 Office · Out 11:45 Office · In 12:10 Office · Out 18:05 Office" shows on the employee's Today card, their day detail and My work time, and on HR's "Where they punched". A day HR reset with Reset check-in keeps its old punches on show.
- The day record is still the summary: first check-in to latest check-out. Hours, short day, half day and penalties count the same as before, and the gap between two sessions still counts as worked.
- Migration: `hr_lite_attendance_punches`. Days punched before this release have no punch rows and show as before.

## [0.45.0] - 2026-10-15

- HR can change a WFH request after deciding it. On an approved or rejected request, the "Change this WFH" card lets HR set new dates and switch between Approved and Rejected, with a required reason. For example, a request rejected for 19–23 Oct can be approved for 20–21 Oct only. Past dates are allowed so a request can match the days actually worked from home, up to 60 days long. It can't clash with that person's other pending or approved WFH. The audit log records the old and new dates and decision ("wfh.changed"), and the employee gets the approved/rejected notice with the reason. Attendance days already punched are not rewritten.

## [0.44.0] - 2026-10-15

- HR can reset today's punch when someone taps by mistake again (after their one "Check in again" is used). On the employee's attendance page, tap today, give the reason, then pick a reset. Each one asks OK/Cancel first. **Reset check-out** puts them back in: the first check-in stands, their work mode reopens, and they check out later. **Reset check-in** clears the whole day so they check in fresh. Both are audited and the employee is notified.
- Removing a day's punch now also lifts that check-in's late penalties, recorded as removed by HR with the reason. Before, checking in again was charged twice.
- `data-turbo-confirm` can sit on a button as well as a form, so one form can hold several confirmed actions.

## [0.43.0] - 2026-10-15

- Shorter day: HR can give one employee 30, 60 or 90 minutes off the working day, for example for a long commute. It's set on their profile, with a required reason. The reason is encrypted, kept out of the audit trail, and seen only by HR. Their day becomes the Settings day minus the allowance (8h30 − 90 min = 7h). That drives their "+30 min", "Short by", checkout due time, half-day line check and slot picker. They see "Your day 7h 00m" on their attendance card. This is separate from the late buffer, which still only delays the late clock.
- `EmployeeProfile.day_minutes_for(user_id)` is the one place that works out a person's day.
- Migration: `hours_allowance_minutes` and `hours_allowance_reason` on `hr_lite_employee_profiles`.

## [0.42.1] - 2026-10-15

- "Check in again" works once a day, and only inside the hours HR sets in Settings (default 09:00–20:00). Once it has been used, or outside those hours, the card shows "Check in again is open once a day, 09:00–20:00." with no button, and the server refuses the punch with the same message. This replaces 0.41.0's "as many times as needed".
- Migration: `hr_lite_attendance_records.rechecked_in_at`, stamped on the re-check-in.

## [0.42.0] - 2026-10-15

- HR sets the working day in Admin › Settings. The working day is check-in to check-out with the break included (default 510 min = 8h 30m). Settings also hold the half-day line (default 255 min = 4h 15m) and the hours when "Check in again" is open (default 09:00–20:00). Changes are audited.
- A short day is measured in hours worked, not by the clock. The checkout due time is the first check-in + the working day + that day's penalties, so someone who comes at 9:00 and leaves at 17:30 has done 8h30 and gets no "+30 min". Before, the due time was the slot start + 8h30, so an early start still counted as short.
- A day becomes a half day, with the notice, only when the hours worked are under the half-day line ("You worked 4.0h on 06 Jul, under 4h15 — marked half day"). Short of the working day but above the line: only the +30 min on the next working day. Before, anything under 8h was a half day.
- One working day for everyone: probation staff no longer need 9h.
- `config.work_hours` still turns the hours rules on (nil = off), and `week` is still read. `day` and `probation_day` are no longer read. `AttendanceSlot::DAY_MINUTES` is removed. The slot picker shows each check-out time from the Settings day.
- Migration: four columns on `hr_lite_settings`.

## [0.41.0] - 2026-10-15

- Check out asks first: "Check out now? Your check-out is saved as soon as you press OK." The check-out is recorded only on OK; Cancel leaves you checked in. This covers both the day's Check out and "Check out yesterday's shift".
- Check in again: after checking out, the card offers "Check in again", as many times as needed in a day. It reopens the day. The first check-in time stands and the check-out is cleared until the next one. The gap shows as Offline on the work-mode timeline, so working time excludes it, and the new session takes this punch's work mode. Re-checking in does not apply the late-arrival rules again. "Update check-out" is gone: check in again, then check out.

## [0.40.2] - 2026-10-15

- ID card: a long name no longer runs off the card. When someone has no name and their email stands in for it ("sageashish2714@gmail.com"), it breaks before the "@" onto a second line. Any other unbroken word breaks wherever it has to.

## [0.40.1] - 2026-10-15

- Managers see their team's tabs. A Manager (leave and attendance at team scope) now gets Home › Company overview, Attendance › Team and Work modes, Leave › Team balances, Inbox (All, Leave requests, Comp-off, Attendance fixes, WFH, Home locations) and Admin › Reports. Those pages already let a manager in and show only their team's rows. The menu hid them unless you had the permission across the whole company or were leadership.
- These tabs now use the same check as their page (`hr_operations?`, which `Admin::BaseController` also uses), so they can't drift apart. Attendance › Team work time drops the expense-approver rule, because its page never admitted expense approvers. Admin › Reports shows for anyone who can open at least one report, which includes Finance.
- A manager's Inbox count and All list hold only their team's requests: each queue is scoped by the viewer's reach (0.40.0).
- The person tab row (0.39.0) reads `hr_operations?` too, instead of repeating its three permission checks.

## [0.40.0] - 2026-10-15

- Inbox › All lists everything waiting on you in one place: approval-flow steps, plus every leave request, comp-off, attendance fix, WFH request, home location, claim and document waiting in the queues you can decide. Rows run oldest first. Each row has an Open button that goes to that queue's own page, where you decide as before. Inline Approve/Reject is not built yet.
- Inbox shows how many items are waiting, on the menu and on each queue tab. On the phone the count sits on the icon's corner, so the bar keeps its height. Before, the queue tabs counted every pending request in the company. Now they count only what you can decide (your reach, never your own requests), the same scope each queue page uses to decide.
- All opens Inbox whenever you can see any queue, not only when an approval flow is active. Someone with nothing to decide still has no Inbox.
- Each Inbox tab's `badge:` is replaced by `queue:`, a scoped relation that drives both the counts and the All list.

## [0.39.0] - 2026-10-15

- One person's records are tabs: Overview, Attendance, Work time, Documents, Tax, Timeline, ID card. The row replaces the page's usual tab row on the seven per-person pages (the employee page, their attendance month, work time, documents, tax, timeline and ID card), so HR steps through someone's records without picking them again.
- Each tab shows only when its page would open for the viewer, using the same check that page makes. A manager sees their own report's Attendance, Timeline and ID card. A colleague sees no record tabs, and the timeline keeps the People tabs. A row with a single tab is not drawn.
- Employee page: the Edit button stays. New appraisal, Role change, Start PIP and New structure fold into one "Manage" button. The ID card, Timeline, Work time, Attendance and Documents buttons are now tabs.
- Layout: a page can fill the tab row slot itself with `content_for(:tabrow)`.

## [0.38.1] - 2026-10-15

- Each of the nine places has a stroke icon in the rail, the phone bar and the More sheet. Icons are `aria-hidden`, and the label always shows beside the icon (in the phone bar, under it). Tabs carry no icons.
- The More sheet is one column. Under each place it lists that person's tabs in it ("Profile, Documents, ID card, Career, Timeline"), on one line that ends in "…" when it runs long.
- The rail spaces its links 8 px apart (was 2 px), now that it holds nine items rather than about forty.

## [0.38.0] - 2026-10-15

- The menu has nine places instead of about 40 links in eight groups: Home, Attendance, Leave, Inbox, Pay, People, Me, Help, Admin. Each place has a row of tabs at the top of its pages. Your own tabs and your team's sit side by side, so "My attendance", "My work time", "Team" and "Team work time" are neighbours. Each place opens on its first tab, and a place shows only when at least one of its tabs does.
- No URL changes: every page keeps its address, so bookmarks and host links still work.
- One name, one meaning. The two "Approvals", "Documents", "Policies", "Benefits", "Tax" and "Loans" items are gone. HR's approval queues are tabs in Inbox (Leave requests, Comp-off, Attendance fixes, WFH, Home locations, Claims, Documents to verify, CA review), with their pending counts. Payroll and Payroll approval are one Pay › Payroll tab. "My work time", which had no menu link, is an Attendance tab.
- Phone: the bar holds the first four places; More lists the rest, 44 px tall with 8 px between rows (it was 2 px). The tab row scrolls sideways inside itself, never the page, and centres the current tab.
- Every tab is gated by the check its own page makes, so no menu link ends on "access denied". This fixes links the old menu showed to people who could not open them: Expenses, Benefits, Policies and Ask HR for someone without that permission (for example a CA), Organisation › Policies for leadership without `policy.manage`, and Roles for a superadmin without `role.manage`.
- `ApplicationHelper::NAV_ITEMS`, `ADMIN_NAV_ITEMS`, `LEADERSHIP_NAV_ITEMS` and `SUPERADMIN_NAV_ITEMS` are replaced by `SECTIONS`. The `admin/shared/_approvals_tabs` partial is removed; the layout's tab row replaces it.

## [0.37.3] - 2026-10-14

- Admin → Employees → a person now links to their Work time, Attendance and Documents next to Timeline and ID card. Each button shows only when the viewer can open that screen for that person.

## [0.37.2] - 2026-10-14

- Employee timeline no longer overlaps itself: the work-time day strip reused the `.hrl-timeline` class and squashed the timeline list to 2rem, so each month's events ran into the next month's heading. The day strip is now `.hrl-daystrip`.

## [0.37.1] - 2026-10-14

- A WFH request still waiting for HR now lets the person check in away from the office on that day (HR has 24 hours to decide). The day is flagged "WFH request pending HR approval: <reason>", and HR gets the flagged-punch alert with that reason. HR was already told when the request was raised. Rejected requests and requests for other dates are still refused.

## [0.37.0] - 2026-10-14

- Home detection: a WFH check-in matches any approved home within 500 m, and the nearest one becomes active. From anywhere else the punch card asks "Is this your home location?". Yes saves the place as an approved, active home straight away (a GPS fix good to 500 m, fewer than three live homes, audit row `work_location.self_saved`). No checks in as Travelling. The question comes back at every check-in from a place that is not a home.
- WFH locations: "Register here" saves an approved home at once, and the first one becomes active. With three live homes the employee can no longer use, switch or remove one (refused server-side too); HR has a Remove button on Admin → WFH locations, which now opens on approved homes. Removing a home never rewrites past attendance.
- Travel: any WFH employee (not only field staff) may check in or out as Travelling away from their homes. A day begun at home that checks out away from every home must tick "I am travelling". A travel day can end at home without asking. No HR approval; the place is always shown.
- Every punch records its place (office, home, travel), the matched home on check-in and check-out, and metres to the nearest home. New columns on `hr_lite_attendance_records`: `check_in_place`, `check_out_place`, `check_out_work_location_id`, `check_in_home_m`, `check_out_home_m` (migration 20261014031000; older days stay blank).
- Daily trail: My work time (private), HR's per-person attendance and HR work time show "Check-in: Home (name) · 09:15 · 35 m from home · ±20 m", the same for check-out, and a "View route on Google Maps" link from start to end. Today's check-ins adds "Check-in: Home → Check-out: Travel" to each person.
- Messages: `HOME_ASK_MESSAGE`, `HOME_CAP_MESSAGE`, `HOME_FIX_MESSAGE` and `TRAVEL_OUT_MESSAGE` replace `HOME_OFF_SITE_MESSAGE` and `NO_HOME_MESSAGE`. `WorkLocation::MAX_ACCURACY_M` is now 500 (was 100).
- Choice rows (radio/checkbox) inside a `.hrl-field` keep their 44px row layout and 8px gaps (the field-staff check-in choices were affected too).

## [0.36.1] - 2026-10-14

- The home page punch card has a "Request WFH" button beside Apply leave (when the office geofence is on).
- A check-in refused for being outside the office now carries a "Request WFH" button in the warning, straight to the WFH request form. Before, the only way there was a small link at the bottom of the punch card.

## [0.36.0] - 2026-10-13

- Pick how long a mode lasts: Busy, Meeting and Out of office offer 15 min, 30 min, 1 h, 2 h, 4 h or 1 day (30 min preselected); Travelling and Client meeting also offer "Until I change it" (the default). Lunch and short break offer only lengths within their company limit — lunch 15 or 30 min by default — and one tap still takes the full limit; a longer break is refused. Every mode ends on its own at the picked time; the longest is a day. The choices are real radio buttons shown as 44px chips with 8px gaps.

## [0.35.1] - 2026-10-13

- Spacing: forms, buttons and expandable sections stacked in a card no longer touch (only form fields carried spacing, so "Set a status" sat on "Change my mode", "Save status" on "Check in", "Out of office" on "Check out"). One card-level rule gives them a 12px gap. The emoji grid, lead picker, check-in badges, punch-card links (now wrapping as whole items, no dangling dots) and the admin month's In/Out map links all keep at least the 8px gap between touch targets. Measured at 360 px and 1280 px across Home, Attendance, WFH, WFH locations, My work time, Team and the HR work-mode, WFH, locations, work-time, attendance, holidays and employee screens: no stacked targets closer than 8px, no horizontal scroll.

## [0.35.0] - 2026-10-13

- Today's check-ins on Home: everyone in today, split into on time, late and not in yet (leave, holidays and weekends left out). "On time" uses each person's own slot plus their HR buffer and the grace minutes, the same rule as the late penalty. Hover or tap a person for their check-in, how late, check-out and hours worked (or hours so far).
- Custom status, Slack-style: your own text and an emoji (pick from a grid or type one), clearing after 30 minutes, 1 hour, 4 hours, today, or never. It works without a check-in, survives check-out and the nightly close, shows beside your name on the team board, and is never counted in work-time analytics.
- Meetings from the calendar. With `config.calendar_events` and `config.calendar_users` set, Meeting mode starts on its own when a calendar meeting begins and ends with it. `CalendarMeetingSyncJob` runs on a schedule and can sync one person instantly (for calendar change notifications): a cancelled or declined invite ends the meeting, a moved one moves it, and nothing overrides a break or a mode the person chose.
- One-click "Connect Google Calendar" on the punch card (`config.calendar_connection`): the host supplies the connect and disconnect links, so anyone can link a personal Gmail calendar alongside the organisation's Workspace calendars.
- Do not disturb: while someone is Busy or in a meeting, their HR emails wait until it ends; the bell still lands.
- Link a meeting, client meeting or trip to a CRM lead (`config.crm_search`, `config.crm_find`): a type-ahead picker in the forms, and the HR timeline links to the lead.
- Work time for a finished period is cached, keyed on the newest change to its events and check-ins, so corrections show at once. Today is always worked out live.
- Tap a chart segment on a phone to see its details (no hover there); segments are keyboard-focusable.

## [0.34.0] - 2026-10-13

- Holidays per office. A holiday applies to every office or to one (Admin → Holidays: "Applies to", also for bulk paste), and each employee can belong to an office (Admin → Employee: Office). Everything that decides whether a day is a working day now uses that person's calendar: attendance and absences, the nightly close, leave day counts and balances, loss of pay and payslips, comp-off, self-fix tickets, late carry-over, the team board, work status and weekly hours. Employees see their own office's holidays; announcements go only to the office concerned. People with no office get the all-office holidays, exactly as before. Two offices may now close on the same date.

## [0.33.0] - 2026-10-13

- Work time. Time per work mode, worked out from the mode timeline on every request (a correction shows at once; a break on top of a work mode counts once, as the break). Periods: day, week, month, quarter, year, custom (up to 366 days). Working time = in office, WFH, travelling, client and other meetings, busy; breaks = lunch and short breaks; out of office and offline are shown apart and never counted as working. Employees see their own under My work time; others need the new `work_analytics.view` permission (HR, Leadership and Super Admin get it; Manager does not by default) on Admin → Work time, where opening one person's breakdown is audited. Charts are server-drawn SVG: summary cards, a share donut with its denominator stated, stacked bars that open a day, and an hour-by-hour day strip. HR also gets a "worth a look" list: missing check-outs, worked days with no modes, modes with no check-in.

## [0.32.0] - 2026-10-13

- Work modes (with `office_geofence`). Check-in sets the day's mode automatically: inside an office radius it is In office; on an approved WFH day (dated or permanent) it must be within 500 m of the person's active approved home location; field staff (a profile switch) may check in from anywhere as Travelling or Client meeting, saying why and where. Check-out ends everything and sets Offline. Employees switch to In office, WFH, Travelling, Client meeting, Meeting, Lunch break (one a day, ends itself at the limit), Short break, Busy or Out of office; a mode is a status and never changes where the day's attendance was authorised. Timed modes end on the server (`WorkModeExpireJob`), with or without the page open. Holidays, leave and sick leave show automatically from their own records and take precedence. Every change is kept in a timeline with its source (system, employee, HR) and audited.
- WFH locations: employees register up to three places from the device ("Register here", never typed); HR approves each from Approvals → Locations. Teammates see "Home", never the address or coordinates.
- Mode icons beside names on the punch card and team board (a dot marks a system-set mode), team filters by department, mode and availability, and an HR Work modes board: live counts per mode, who needs review, field check-ins, a person's day timeline, a Sales view, and HR override with a reason. Lunch and short-break limits live in Admin → Settings.
- Permanent WFH now means standing WFH approval for every working day; check-in still has to be at an approved home location.

## [0.31.0] - 2026-10-13

- Office geofence (`config.office_geofence = true`, off by default). A check-in must come from inside an active office's radius (Admin → Offices), with a GPS fix at least that precise; otherwise it is refused with "You are not within the office location. Please request Work From Home (WFH) approval from HR." A denied or failed location says why. Check-out is unchanged.
- Work from home requests. Employees request one or more dates from today up to 30 days ahead, with a reason; a 30-day calendar marks pending, approved and rejected dates. Overlapping live requests are refused. HR approves or rejects (a remark is required to reject) from Approvals → WFH; nobody decides their own. Only an approved request covering today lets a check-in skip the geofence; the day's record links to it and shows "WFH". Submission and decisions are audited and notified; a notification failure never blocks either.
- HR gives WFH directly from the WFH board: approved at once, from today onwards, up to 60 days per grant. Audited (`wfh.granted`) and the employee is told.
- Permanent WFH: a profile switch HR sets. The person checks in from anywhere; a check-in inside an office radius is recorded as office, not WFH. The same holds for a date-approved WFH day. Attendance records carry `wfh` and show "WFH" only for remote check-ins.
- WFH board for HR: employees requested and approved, pending and rejected counts, who is home on a chosen date (approved requests and permanent WFH, each person once) with whether they checked in from home or the office, and every schedule, filtered by date range, name, department, status and WFH attendance.

## [0.30.0] - 2026-10-13

- Attendance slots (`config.attendance_slots = true`, off by default). Employees pick a check-in slot (09:00, 09:30, 10:00 or 10:30; checkout 8h30 later) for today, this week or this month. Saving locks it. HR sets or unlocks a slot from the employee's attendance page. No slot means 10:00.
- Late penalties. After 5 minutes of grace, each started half hour late adds 30 minutes to that day's checkout. A check-in after 11:00 also adds 1 hour to each of the next two working days, and one after 11:30 makes the day a half day (an approved regularization ticket lifts it). Leaving before the required checkout adds 30 minutes to the next working day (nightly close job). The punch card shows the slot, the required checkout, time left and any shortage, and My attendance lists the month's penalties. HR removes a penalty with a reason; the row is kept.
- Late buffer. HR gives an employee 1h or 2h with a reason (parental care, medical, health, other) on their profile. It delays the penalty clock. Colleagues see the category on the team board; the note is HR-only and encrypted.

## [0.29.0] - 2026-10-11

- ID card: Share button. Draws front and back side by side into one PNG and opens the phone's share sheet (WhatsApp, mail…); desktops download the PNG. The card photo is now served through the Active Storage proxy (same site), so it shows up in the image when storage redirects to a cloud bucket. Vendors html-to-image 1.11.11 (MIT).
- ID card: adjust the photo before uploading. The chosen picture previews inside the card's frame; drag to move it, slide to zoom, and the upload is exactly what the frame shows (a 560 px wide JPEG).

## [0.28.0] - 2026-10-10

- HR and leadership can cancel any approved or pending leave at any time, past dates included. A reason is required; it is kept as the decision note and in the audit log. Employees still cancel their own leave only before it starts. A cancelled past day with no punch shows as absent.
- Leave always accrues from the joining date. Somebody with no joining date (no HR profile) now accrues nothing instead of a full year, and the team balances grid flags them with "No joining date".

## [0.27.0] - 2026-10-10

- HR and admins can fix leave they recorded (type, dates, half day) at any time, past dates included, without cancelling it. A reason is required; it is kept as the decision note and in the audit log (`leave.corrected`), and the balance and loss-of-pay split are worked out again.

## [0.26.0] - 2026-10-10

Two migrations: `hr_lite_ca_reviews`, and a data migration creating the CA role and giving Super Admin the new `payroll.verify` permission. Schedule `CaReviewReminderJob` weekly and `CaReviewOverdueJob` on 31 March.

### Added
- CA year-end review: a new **CA** role for an outside chartered accountant (reads every slip, salary structure and tax declaration with its proofs; verifies; nothing else). CA logins without an HR profile are not staff — `HrLite.employees` leaves them out, so attendance, payroll, team screens and broadcasts never count them.
- "CA review" (`/admin/ca_reviews`): progress for the financial year (slips and declarations verified, flags open), tabs for salary slips and tax declarations, filters (to review, flagged, verified, resolved), Verify, Flag with a required note, and "Verify all shown". A flag tells approvers and payroll (`ca.flagged`); they fix it the normal way and Mark resolved with a note. A published slip is never edited. `HrLite::CaReview`.
- `CaReviewReminderJob` (weekly, acts only in March) and `CaReviewOverdueJob` (31 March): what is left, to the CA reviewers and then to payroll and HR.
- A CA (`payroll.view`, all) can open any slip read-only.

## [0.25.0] - 2026-10-10

Three migrations: `senior` and `landlord_pan` (encrypted) on declaration lines; a data migration adding the FY 2026-27 and October 2026 rate cards to installs that already have cards; a data migration giving HR `tax.view` and `tax.manage` (all).

### Added
- Statutory cards ship for FY 2026-27 (Finance Act 2026 left slabs, standard deduction and the §87A rebate unchanged; the Income-tax Act 2025 is in force) and from 1 October 2026, when the EPF/EPS/EDLI wage ceiling rose to ₹25,000 (Notification S.O. 5109(E), 17 Sep 2026; applied from October payroll, so September stays on ₹15,000). Both are seeded already verified, with the source in the card's notes. Cards may now take effect on the 1st of any month for a change notified mid-year. `StatutoryRateCard::SOURCES`.
- `HrLite::TaxComputation`: a person's income tax worked out now — the structure in force, the slips already paid and the declaration — for both regimes, using payroll's own TDS calculator. Each step is shown: salary paid and expected, HRA exemption, standard deduction, every deduction with what was claimed, what counts and the limit, taxable income, each slab, tax with rebate and cess, TDS deducted and each remaining month. `Calculators::Tds.slab_rows`.
- The legal limits apply by themselves (old regime): Sec 123 / 80C ₹1,50,000, Sec 124 / 80CCD(1B) ₹50,000, home-loan interest ₹2,00,000, Sec 126 / 80D ₹25,000 or ₹50,000 for a senior — now with a separate line for parents. HRA is the least of the HRA received, rent less 10% of Basic and 50% (metro) / 40% of Basic. A landlord's PAN is required above ₹1,00,000 of rent. Payroll's TDS uses the same capped figures.
- Proof on every declaration line: PDF, JPG or PNG up to 5 MB each. HR opens each file through an audited download (`tax_proof.downloaded`) and can "Accept all and verify" in one click.
- The employee's Tax page leads with this year's tax, TDS a month, deducted and still to deduct, the two regimes side by side with the cheaper one named, and the full working. It re-works the tax as you type (`POST /tax_declaration/preview`, `hr_lite/tax_preview.js`), nothing saved; each line's limit bar follows the amount.
- HR and admin: the full working on every declaration, both regimes; "Everyone's tax" (`/admin/tax_declarations/overview`) lists each person's regime, tax, TDS so far and a month, the cheaper regime, and declaration status; each name opens that person's working whether or not they filed. HR gets a "Tax checks" link under Manage.

### Changed
- Section labels name the Income-tax Act 2025 section beside the old one ("Sec 123 (old 80C) — …").
- A claim above its legal limit no longer lowers TDS beyond the limit.

## [0.24.0] - 2026-10-10

Three migrations: `annual_ctc` (encrypted) and `metro` on salary structures; `first_approved_by_id`, `first_approved_at` and `auto_approved_at` on payroll runs; and a data migration granting the new `payroll.approve` permission to HR and Super Admin, plus `payroll.view`, `salary.view`, `salary.manage` and `profile.manage` to HR. Schedule `HrLite::PayrollAutoApproveJob` on the 3rd.

### Added
- Salary structures take the Annual CTC only. Saving splits it — Basic 50% of CTC (the labour codes' wage floor), HRA 50% of Basic for a metro (new "Works in a metro" box) and 40% elsewhere, employer PF, ESI and gratuity (4.81% of Basic) inside the CTC, special allowance the rest — and stores the CTC, encrypted. The form shows the monthly split read-only; Basic, HRA, special and other are no longer typed. Existing structures keep their numbers until next saved, and their CTC is unchanged (gratuity is counted only on a CTC-split structure). `SalaryStructure::GRATUITY_RATE`, `#gratuity`.
- Payroll needs two approvals: anyone with `payroll.approve` approves a reviewed run (Approve), and a second, different person — one of the two able to run payroll — approves it again, which finalizes and publishes it. Recomputing clears the first approval. The run page says who approved and what is left. Approvers without `payroll.manage` (HR) get a "Payroll approval" link under Manage, read every run and approve, but cannot compute, unlock or delete.
- `HrLite::PayrollAutoApproveJob`: on the 3rd, a run still in review is approved and published by the system (`auto_approved_at`, audit `payroll.auto_approved`), unless it has blocking warnings — no salary structure for someone, a state with no PT slabs, or a statutory rate card that is last year's or not yet verified — when approvers hear `payroll.overdue` instead.
- Payroll warns when leave or attendance fixes for the month are still pending: they are paid as loss of pay until approved.

### Changed
- HR (role defaults and, on existing installs, the data migration) can now set salary structures, read and approve payroll, and edit employee profiles — which includes the screens gated on `profile.manage`: employees, resignations, awards, leave types, holidays, offices, company settings and the audit trail. Roles stay `role.manage`.
- Salary structures are gated on `salary.manage` (was `payroll.manage`), and the employee page shows them to `salary.view`.
- The single-person Finalize button and route are gone: a run is finalized by its second approval. Publish stays for a run unlocked and re-approved.
- `PayrollAutoDraftJob` notifies `payroll.approve` holders as well as `payroll.manage`.

## [0.23.2] - 2026-10-10

No migrations.

### Added
- Timeline "Private records" card: a Leave balance line per leave type for the current leave year ("Casual leave · 7 of 10 left"), and pending or rejected leave requests ("Casual leave — pending"), for the employee and anyone `leave.view` reaches (their manager, HR). `leave_requests/_balance_chips` takes optional `user:` and `bare:` locals.

## [0.23.1] - 2026-10-10

No migrations.

### Added
- An employee's admin month (Team attendance → name) lists "Where they punched": each day's check-in and check-out time and place, a Map link that opens the exact spot in Google Maps, and how far apart the two were (warning badge over 500 m).

## [0.23.0] - 2026-10-10

Two migrations: `hr_lite_performance_plans` and `hr_lite_awards`. No new permission keys.

### Added
- Employee timeline: `/timeline` (your own) and `/people/:user_id/timeline` (anyone's), with a year picker; every name on the org chart links to it, and the admin employee page has a Timeline button. A header card gives role, department, joining date and tenure. Below it, two cards on a dot-and-rail list grouped by month, each event labelled in words (Leave, Promotion, Kudos, Award, Pay, Performance…). "Public timeline", which everyone sees: joining and exit, role changes in effect, kudos received and given, awards, and approved leave (colleagues see "On leave" without the type). "Private records", on a shaded card with a dashed rail and hollow dots, shown only to the employee and to whoever the permission reaches, and absent altogether for anyone else: bonus, incentive and arrears items and loans (`payroll.view`), approved and reimbursed expenses (`expense.approve`), shared appraisals and PIPs (`appraisal.view`), approved attendance fixes (`attendance.view`), comp-off earned (`leave.view`), assets given and returned (`asset.view`), verified documents (each document's own `readable_by?`), resignation filed and accepted (`resignation.view`), probation end (`profile.view`) and resolved help-desk requests (`hr_request.manage`). New CSS: `.hrl-timeline`, `.hrl-timeline__month`, `.hrl-timeline__item`, `.hrl-timeline__title`, `.hrl-card--private`. `HrLite::Timeline` reads existing records only.
- Performance improvement plans (`HrLite::PerformancePlan`): Super Admin starts one at Organisation → PIPs (`/admin/performance_plans`, or "Start PIP" on the employee page) with goals and a review date, then marks it extended, passed or failed; passed or failed stamps `closed_at` and freezes the plan. The employee hears `pip.started` and `pip.closed` (bell and email, never leadership). PIPs are money tier in the audit trail, like appraisals.
- Employee of the Month, Quarter and Year (`HrLite::Award`): Leadership picks the winner and writes a citation at Organisation → Awards (`/admin/awards`); one winner per period, saved as the period's first day. The winner hears `award.won`, and a Home card shows the current winner of each to everyone.
- Deviation from the plan: PIPs sit with appraisals under the Super Admin screens (`SuperadminController`) and Awards under Leadership (`LeadershipController`), rather than new permission keys, so existing installs need no role changes.

## [0.22.1] - 2026-10-09

### Added
- Location help on the punch card: when a punch has no GPS, the card lists the steps to turn location on for the device in use (iPhone and iPad in Safari, Chrome, Firefox or Edge; Android in Chrome or Samsung Internet; desktop Chrome, Edge, Brave, Firefox or Safari, plus the macOS or Windows location switch). A web page cannot open device settings, so the steps say where to tap. New `.hrl-geo-help` list.

### Changed
- With `config.require_punch_location`, the punch form carries `data-hrl-geo-required` and the browser holds a timed-out or unavailable fix on the page, with the same steps, instead of submitting a punch the server refuses.

## [0.22.0] - 2026-10-09

The HRMS UI/UX pass: Keka/greytHR patterns and a ui-ux-pro-max review of every screen, phone first. No migrations. Hosts that theme through `--hrl-*` variables keep their values; the engine defaults for radius, info background and muted text change (see Changed).

### Added
- Work hours (`config.work_hours = { day: 8, probation_day: 9, week: 40 }`, off by default): the nightly close job marks a Mon–Fri day with a check-out but fewer worked hours than required (9 on probation) as a half day and tells the employee ("You worked 7.0 of 8h on 06 Jul — marked half day"). A regularization ticket with no times and a reason fixes it back to present: self-fixed within the `self_regularization` window and weekly cap, otherwise sent to HR. Home's "Needs a fix" list shows such days as "Short day". New admin screen Team attendance → Weekly hours (`/admin/attendances/week?date=`): each person's Mon–Fri hours, average per worked day, target (`week` less a fifth per holiday or full-day leave; the current week counts only the days already over) and a "Below target" badge. Saturdays are never counted.
- Punch locations on Team attendance: a Location column names where each side was punched (the office whose radius covers it, else "Off-site · 2.0 km from HQ", or "No GPS") and how far apart check-in and check-out were, with a warning badge over 500 m (`AttendanceRecord::PUNCH_GAP_ALERT_M`). A "Where people punched" card counts people per check-in and per check-out place. New `OfficeLocation.place` and `AttendanceRecord#punch_gap_m`.
- `config.require_punch_location = true` refuses a punch with no GPS fix instead of recording and flagging it.
- Theming: new `--hrl-*` variables for the type ramp, line heights, spacing, large and pill radii, extra shadows, focus ring, motion, z-index, tap targets, and the colour roles `--hrl-ink-2`, `--hrl-field` and `--hrl-scrim`. The README lists every variable with its role.
- Keyboard: every focused control shows a 2px accent ring (kudos badge chips included), focus scrolls clear of the app bar and tab bar, and a "Skip to content" link is the first Tab stop so desktop users skip the side rail. Reduced-motion users get no transitions or animations. New `.hrl-sr-only` utility.
- Leave-type badge `.hrl-badge--type`: ink text on grey with an 8px dot in the HR-chosen colour, set inline as `--hrl-type`.
- Navigation: the current screen's link carries `aria-current="page"`, and the phone "More" tab lights up in the accent colour, and carries `aria-current="true"` so screen readers hear it too, when the current screen lives in the sheet or under admin. New helper `hrl_nav_active?(item)`.
- Sub-screens show a 44px "‹ Leaves", "‹ Attendance" or "‹ Calendar" link to their parent tab above the title: balances, comp-off, regularization, holidays, and the leave form and request. A view names its tab with `content_for(:back, "Leaves")`; new `.hrl-backlink`. The leave request's "Back" button gives way to it.
- Attendance day detail: tap any day up to today on My attendance to open a card below the grid (`?day=YYYY-MM-DD#day`) with the day's status (a badge in the cell's colour), check-in, check-out, worked time, half-day part, leave type, holiday name, flag reason and latest regularization ticket. "Fix this day" opens the ticket form with that date filled in, unless the day is a holiday, weekly off or full-day leave, or already has a pending ticket. The whole cell is the link, here and on an employee's admin month (was the digit alone, 8x17px), and day numbers keep the cell's ink. On the admin month a tapped day scrolls to its fix form (`#regularize`), and upcoming days are no longer links. Below 481px the grid alone reaches 4px from the card edge (the card's text keeps its padding) and the cell gap drops to 2px, so cells are 44px wide at 360px.
- Apply for leave: a card under the form, "Out in the next 2 weeks", names colleagues with approved leave from today to 14 days out and their dates, never the leave type (up to 10, then "+N more"). Home's "On leave this week" list and this card share the new `leave_requests/_out_list` partial.
- Home Today card: under the punch button, the card lists the last 7 days that are absent, missing a check-out or flagged ("Mon 5 Jul · Absent"), each with a 44px "Fix" (screen readers hear "Fix Mon 5 Jul") that opens the ticket form for that date. Days with a pending ticket, holidays, weekly offs, full-day leave and days before joining are left out, and so is a shift from yesterday with no check-out yet (a night shift can still be running). Under it, quick actions: Apply leave, Fix a punch, Comp-off and Payslip. The punch card takes an optional `attention:` local; My attendance passes none and shows neither.
- Attendance month grid: a day with a pending regularization ticket on My attendance gets a dashed `--hrl-ink-2` border (`.hrl-mgrid__day--pending`), screen readers hear ", fix pending", and the legend keys it as "Fix pending". The partial takes an optional `pending_dates:` set; an employee's admin month passes none and shows no key.
- Home "My requests": your 5 newest pending leave requests, attendance fixes and comp-off requests, each a 44px row with its dates and a Pending badge that opens the leave request, the ticket list or the comp-off list. The card is left out when nothing is pending.
- Home "Waiting on you": anyone with pending approvals, their own or ones they are covering for a delegator, sees "3 requests waiting on you" with a primary "Review requests" button to the inbox, above the Today card. Approvers with no routed flow (a manager or HR deciding leave, comp-off and attendance fixes off the HR queues) see the same card for the requests they may decide, never their own, and its button opens Leave approvals. Nobody else sees the card. New scope `Approval.pending_for(user)`, which the inbox now uses too. Deviation: the card sits above the Home grid, not inside it, so at 1024px and up it spans both columns instead of stretching to the Today card's height.
- Type-to-filter staff pickers: the existing-staff and "Reports to" selects on the employee form, the loan's Employee and the asset hand-over get a 44px filter box above them (new `select_filter.js`, `.hrl-filter`), labelled for its field ("Filter existing staff", "Filter Reports to", else "Type a name to filter"). Typing "mee" leaves only Meera and picks her; Escape or an emptied box puts back the stored pick, a filter that matches nobody leaves the list as it was (so the field still submits), and Enter never submits the form. The "Existing staff member" label now names its select (a hidden field took its id). The select keeps its name and still submits; without JavaScript it is a plain select. Mark any select with `data-hrl-filter="<label>"` to get one. Deviation: Record leave keeps its type-ahead employee box (a datalist), since it has no select to filter.

### Changed
- Engine defaults: `--hrl-radius` 14px to 16px, `--hrl-radius-sm` 9px to 12px, `--hrl-info-bg` #dbeafe to #eff6ff (accent text on it now 4.75:1) and `--hrl-muted` #6b7280 to #4b5563 (4.5:1 or better on the page background). Hosts that set these variables see no change.
- Type: every screen except the ID card uses the six-step ramp (12/14/16/18/20/24px) and weights 400/600/700. Nothing renders below 12px, and the page title grows from 20px to 24px at 768px.
- Radii: every corner outside the ID card is 12, 16 or 20px or a pill. Month-grid day cells go from 7px to `--hrl-radius-sm`, pills use `--hrl-radius-pill`, and the phone "More" sheet gets 20px top corners (`--hrl-radius-lg`).
- Long text: badges clip at their container's width, buttons wrap long labels, and definition-list values shrink instead of widening the page, so 60-character names no longer cause sideways scroll. Muted badges use `--hrl-ink-2`.
- Forms: inputs are 16px with a `--hrl-field` border (3:1 or better), an invalid field turns its border and label red, hints are styled everywhere, kudos chips and check-row labels are 44px tall with an 8px gap, and the error box is announced and takes focus. Mandatory fields carry `required`, so the browser stops an empty submit. `.hrl-card--warn` (expiring documents) now has its amber fill.
- Phone tab bar: tabs sit 8px apart (`--hrl-gap-target`) and size to their labels, each at least 44px wide, so "Attendance" fits at 320px without tabs touching.
- Side rail (768px and up): every link, the brand and the back-to-CMS link are at least 44px tall (links were 38px).
- Phone app bar: the brand and your name are 44px targets that end in an ellipsis instead of wrapping (the brand never narrower than 44px), your name opens My profile, and the bar stays 61px tall with the notifications link and a 60-character name (was up to 92px). The unread count reads "3 unread" to screen readers.
- Navigation groups: the rail and the phone "More" sheet group your screens under My work, Time, Money, Me and Company (`group:` on `NAV_ITEMS`, which is reordered to keep each group together). Below 481px the sheet shows two columns, so an employee's sheet fits without scrolling (520px, was 661px in a 444px box). It can grow to just below the app bar instead of stopping at 60vh. A scrim dims the page behind it; Escape or a tap on the scrim closes it, and Escape returns focus to More. When `config.back_link` is set, it is the sheet's first row.
- Layout: two-column card grids start at 1024px (was 700px, which clipped the slip's Earnings card at 768px) without a doubled gap below them. Stacked tables also stack between 768 and 1023px beside the side rail. Stacked action cells sit right-aligned with no empty label, the last row loses its 6px band, and side-by-side actions in table mode sit 8px apart. Amount, Net pay, Cover and Dependants headers right-align over their values. New `.hrl-card__link` (44px text link) and `.hrl-row--mb` replace inline margin styles.
- Page actions: below 481px a screen's action buttons (Apply, New claim, Balances...) sit on their own full-width row under the title, starting at the screen edge and sharing the row, so they are easy to reach with a thumb. Icon-only arrows (the Team day pager) keep their own width. From 481px they stay right-aligned beside the title as before. The appraisal and leave-decision "Back" buttons become "‹ Appraisals" and "‹ Approvals" back links.
- Attendance month grid: every day except an upcoming working day shows its state as a code (P, ½, L, ½L, H, WO, A) as well as a colour, and screen readers hear it in words ("16 Oct, Leave", plus "worked" on a punched holiday or weekly off, and "Flagged"). The legend keys every code, Today, Flagged and Upcoming. A half-day leave gets its own half-tinted cell instead of full leave's. Upcoming day numbers use `--hrl-muted` at full strength instead of 45% opacity. The invalid `role="grid"`/`"gridcell"` give way to labelled groups. Check-in and check-out times leave the cells for the day detail.
- Month navigation: on My attendance, the company calendar and an employee's admin month, the bare arrows become "‹ Sep" and "Nov ›" buttons that screen readers hear as "Previous month, September 2026" and "Next month, November 2026". The "Present · Half · Absent" line becomes wrapping badges, P, ½, L (new: leave days) and A, each read as "Present 4 days" and so on.
- Regularization form: one date and two time-only fields (were two date-and-time pickers), with the "leave blank" notes as hints under them. A check-out earlier than the check-in is saved on the next morning for a night shift; a ticket's check-out may fall on the next day only before the check-in's time.
- Company calendar: cells show a short code, "H" for a holiday or "2 off" for leaves, instead of clipped names and leave-type codes, and today gets the accent ring. The legend keys "H Holiday", "N off On leave", "Weekly off" and "Today". Under the legend, a list names every holiday ("Fri 2 Oct: Gandhi Jayanti (holiday)") and colleague on leave ("Fri 16 Oct: Meera, on leave"; a range reads "Tue 29 Jun – Fri 2 Jul") that month, all in one date style. Colleagues show by name only, with no leave type, as on Home. "Holiday list" moves to the page actions, and from 768px cells are 88px tall.
- Today card: while checked in, the badge reads "In since 09:30 · 3h 15m so far" (worked time as of the page load, no timer), the location status under the punch button is a polite live region (`role="status"`) that is never `hidden`, so its first message is announced, and "View my month" is a 44px `.hrl-card__link`.
- Apply for leave: Type is a row of 44px chips that show what is left ("Casual · 9 left", a trailing " leave" dropped from the name, and "Leave without pay · Unpaid"), with the loss-of-pay note as a hint under them, and Day is a chip row with Full day checked. From starts empty, and a blank To means one day ("To (leave blank for one day)"). `?leave_type_id=` and `?date=YYYY-MM-DD` pre-check the type and fill From. The form drops the balance card above it, since the chips show what is left, and the balance card drops its Apply button on My leaves (it stays on Home). New helper `hrl_days` prints day counts without ".0". Deviation: at 360x740 Submit still ends at 921px, below the 687px tab bar (937px before), so it takes one short scroll; From is on the first screen. Five leave types need four chip rows, and the loss-of-pay hint and the 90px reason box stay, so the target "Submit in view" cannot be met without the sticky action bar that was ruled out.
- Leave badges: the balance card reads "Casual leave · 9 of 10 left" (was "CL 9.0/10.0") and it and My leaves' type badges are `.hrl-badge--type`, ink on grey at 16:1 (was the type's colour on its tint, 1.96 to 3.65:1). Day counts drop the ".0" on My leaves, a leave request, Balances, Comp-off, the "N day(s) are beyond your balance" notice, and HR's leave requests, leave balances, comp-off requests and overview; `hrl_days(nil)` shows an em dash.
- My leaves: each request is one tappable row (new `.hrl-listrow`), the type badge and name with the status badge at the end, then "16 Oct · 1 day", about 71px tall at 360px (was a stacked table of about 190px with a small "View" link). A leave request's status badge is coloured like the list's (`hrl_request_status_badge`), so Rejected reads red.
- Leave balances: a primary "Apply" in the page actions, and each card ends in a 44px "Apply" link that opens the form with its type pre-checked. The comp-off card reads "Credited" instead of "Entitled". With no paid type set up, the page shows "No leave types set up yet. Ask HR." instead of a bare title. `.hrl-card__link` is now at least 44px wide as well as tall.
- Home: "Out today" becomes "On leave this week", listing approved leave that overlaps the current Mon–Sun week, and when the list is empty it reads "Nobody is on leave this week." instead of "Everyone's in today.", which claimed attendance it never checked. "Team board" is a 44px `.hrl-card__link`.
- Home: "Next holiday" becomes "Upcoming holidays", listing up to 3 company-wide holidays in the next 60 days ("Fri 2 Oct · Gandhi Jayanti · in 14 days"); optional holidays stay off it. With none due it reads "No holidays in the next 2 months." (was "No upcoming holidays on the calendar."), and its link is a 44px "All holidays" to the holiday list (was "Company calendar").
- Salary slips: the slips list comes first under a "Slips" heading, so the latest View and PDF sit in the first phone screen (were at 899px, behind the tab bar). The salary structure table and TDS note fold into a closed "Show salary structure" disclosure under "My salary", so no structure amounts show until it is opened. Deviation: upcoming and earlier revisions stay visible below it.
- Salary slip (employee and admin views): four tiles open the slip, Net pay, Gross, Deductions and "Payable / LOP days", so Net pay sits at about 172px on a 360px phone (was about 618px, below the fold). Tiles are 2x2 up to 1099px and 4 across from 1100px. The amount in words moves to its own muted 14px line under Net pay, and the Days line below reads "30 payable / 1 LOP of 31" like the tile (was "30.0 payable / 1.0 LOP"). Deviation: new `.hrl-kpis--money` sets the tile amounts at 18px below 481px (24px above), so "₹1,01,612.91" fits a half-width tile at 320px instead of splitting its digits.
- Loans: each loan's Monthly instalment, Repaid so far, Outstanding and Next deduction are a definition list with real text labels at every width (were a stacked table whose labels existed only as CSS `::before` text), and "Already deducted" keeps its Month and Amount headers on phones. With no loans, a 44px "Ask HR about an advance" link opens Ask HR with Payroll query chosen; `?category=` pre-selects any help-desk category.
- My documents: "On file" comes first (its heading at 134px on a 360px phone, was 675px behind the tab bar), and the upload form folds into an "Upload a document" disclosure under it, open when nothing is on file or the upload failed. Category is a row of 44px chips with none chosen and a choice required (Aadhaar was preselected, so any upload could be filed as an Aadhaar); the chip and the list say "PAN", not "Pan". The file picker offers PDFs and images only, and "Open" is a 44px button (was a 14px link) with Remove beside it at every width (in table mode Remove used to drop under it with no gap).
- Ask HR: "What is this about" is a row of 44px chips, one per category and labelled as in the request list ("ID card", not "Id card"), with none chosen and a choice required (was a 12-option select), so one tap picks it. `?category=` still pre-checks one. Deviation: at 360x740 "Send to HR" ends at 820px, below the 687px tab bar (531px before), so it takes one short scroll.
- Tax declaration: Tax regime is two 44px radio rows, "New regime" and "Old regime", each with a hint line under it (was a select whose option text was clipped at 360px). Under the new regime the claims fold into a closed "Deductions (old regime only)" disclosure, so Save draft is on the first phone screen; under the old regime it is open. Each "What it is (optional)" box has a visible muted label in place of its placeholder, 14px below its amount (was touching it). Save draft and Submit to HR share one action row under the claims, with Submit to HR the only primary button (Save draft is primary until there is something to submit). Submit to HR saves what is on screen and then submits it (it used to submit the last saved draft and drop unsaved edits). A failed save reopens the claims under the new regime too, so the red field shows. The form still posts `tax_declaration[regime]`.
- New claim: each category option says up front whether it needs a receipt and what is left of its cap this month, "Client entertainment (receipt needed, ₹5,000.00 left this month)", from the same figures as the Expenses screen; a category with no cap and no receipt rule shows its name alone. The receipt hint reads "Needed when the category says "receipt needed"." (was "the form will say so if yours does", which it did only after a failed submit). Deviation: at 360px the closed select clips a long label once chosen; the full text shows in the option list before choosing.
- Kudos wall: the composer folds into a full-width "Give kudos" button that opens it (open again after a failed post, with the error), so the first kudo sits at about 278px on a 360px phone (was about 540px).
- Holidays and Team board: past holidays are muted, and the next company-wide holiday (the one Home leads with, never an optional day) carries a "Next" badge beside its name. "Optional" sits beside the name too, so the blank-headed badge column and its empty cells are gone at every width. On the Team board today's "Not in yet" is a grey badge (was red, before anyone could be late); a past day with no punch stays a red "Absent". The stacked hours label reads "Hours today" or "Hours that day" like its column header, and "Raise a regularization ticket" is a 44px `.hrl-card__link`.
- Row actions: a policy's title on Policies and "Open" on Waiting on you are 44px buttons (were text links about 20px tall), and My HR profile's "Org chart" is its own 44px button under the details (was "· Org chart" inline after Reports to). A badge in a stacked table cell no longer stretches to the height of a button beside it, and in table mode a row with a 44px button centres its other cells on it, so a policy's version, date and acknowledgement line up with its title (they sat 12px higher).
- Expenses and Ask HR: claims and requests are `.hrl-listrow` rows instead of stacked tables (were about 263px and 255px tall at 360px). A claim reads its description and amount, then date, category and status (plus the payroll month or HR's note), with Withdraw at the right of the second line: 96px at 768px and up, 116px at 360px when the description wraps. An Ask HR request is one tappable row, subject and status, then category and date (89px at 360px when the subject wraps, 70px at 768px and up), and its Withdraw moves onto the request's page. `.hrl-listrow` wraps long unbroken text, and its title line (first child) uses the tight line height, so a two-line title is 40px. Deviations: a claim row is not a link, since a claim has no page of its own and Withdraw cannot sit inside a link; claims carry no "Receipt needed" badge, since a claim in a receipt-required category cannot be saved without one.
- HR admin tables: Team leave balances and an employee's Salary structures stack into labelled rows on phones and beside the side rail (768 to 1023px), like the engine's other tables, so neither scrolls sideways at 360px (they hid 20px and up to 33px). Each balance is labelled with its leave type's code ("CL 10 left, 0/10 used"), and a salary structure's Edit is a 44px button (was a 24x21px link). From 1024px both stay tables.
- HR admin forms: an employee's Blood group is a row of 44px chips, "Not set" and the eight groups, with the stored group checked (was a 9-option select); "Not set" saves no blood group (the blank option used to save an empty string). Add asset's Category is a row of 44px chips with none chosen and a choice required (was a select with "Other" preselected from the column default). Chips are at least 44px wide, so "A-" and "B-" no longer fall 1px short. The read-only Employee code on the edit form is now named by its label (the label pointed at no field).
- HR approvals tabs (Leaves, Comp-off, Regularization, Balances): the current tab carries `aria-current="page"`, so screen readers hear which one is open, not only see it in the accent colour. The tabs take 8px side padding (new `.hrl-row--tabs`), so all four sit in one row from 768px beside the side rail (469px of 485px with both pending counts showing; they needed 533px and wrapped). Below 481px they wrap with 9.6px gaps.
- HR overview: the Pending approvals card's "All requests" link is a 44px `.hrl-card__link` (was 73x16px small text). The KPI tiles are unchanged.

### Fixed
- Attendance: a flagged punch's reason shows as text on the Today card ("Flagged: Check-in 2.4 km from Head office") instead of a hover-only tooltip that phones and screen readers never reached. The month grid's flag dot is hidden from screen readers; the day's label already says "Flagged".
- Team attendance: the day arrows are heard as "Previous day, Wednesday 7 October" and "Next day, …", a flagged row prints its reason beside the badge instead of in a tooltip, and "Edit / half day" is a 44px link (was 86x16) that opens the employee's month at the fix form.
- Attendance month grid: today with no punch yet shows "Today" with an accent ring instead of a red "A", and the Absent count on My attendance and an employee's admin month leaves it out. Every today cell gets the ring. Only the views change: `DayStatus` and `AttendanceSummary`, and so payroll, still count an unpunched today as absent.
- A double tap on a submit button sends one request: the button locks (dimmed, `aria-busy`) once the form submits, stays live when a confirm prompt is cancelled, and unlocks when Back restores the page. Punch forms keep their own location flow.
- Tax declaration: reopening a saved declaration shows a line for every section again (80C, 80D, NPS, home-loan interest, HRA, other), not only the sections already claimed, so a claim can be added in another section after the first save.

## [0.21.3] - 2026-10-09

### Fixed
- Phones: My attendance, the team calendar and an employee's attendance in admin no longer run wider than the screen once a month has punches; Sa/Su are back and check-in/check-out stack in each day.
- Phones: a long name or an email as the display name in the top bar no longer widens every screen and pushes the tab bar off.
- Phones: long links, file names and emails in policies, HR requests, appraisals, flashes and stacked tables (audit trail, approvals, team board, request lists) wrap instead of widening the page or hiding values.
- Admin employee profile with a salary card fits a phone; payroll and overview tiles go 2×2 below 1100px so amounts stay on one line beside the side rail.

## [0.21.2] - 2026-10-07

### Fixed
- HR recording leave for an employee on probation is no longer refused by the 1-day-a-month cap; the cap still applies when the employee applies themselves.

## [0.21.1] - 2026-10-07

### Fixed
- Admin "Team leave balances" now shows used/entitled per type, not only what is left.

## [0.21.0] - 2026-10-06

Three migrations: `hr_lite_employee_profiles.probation_until` (date),
`hr_lite_leave_requests.half_day_part` and
`hr_lite_attendance_records.half_day_part` (string).

### Added

- **Probation.** `config.probation_months` (e.g. 6) gives every new hire a
  `probation_until` date of joining + N months. HR edits it per employee on
  the profile form: blank removes the tag, a date adds or extends it.
  While on probation an employee can take at most 1 day of leave (any type,
  half days count 0.5) per calendar month; the request is refused at apply.
  A "Probation" badge shows on the employee list, the admin profile and the
  employee's own profile, and drops off by itself after the date.
  Existing employees are not tagged — the host backfills or HR sets them.
- **Full day / First half / Second half.** The leave forms (employee and
  HR-recorded) and HR's attendance day form use one "Day" picker instead
  of a half-day checkbox / status select. A half still counts 0.5; the
  label reads "05 Jul (first half)", and the team board shows which half.

## [0.20.2] - 2026-10-05

No migration.

### Changed

- **Leave team notice goes out on apply, by email too.** The whole team
  (minus the applicant) gets the bell and an email the moment leave is
  applied, not after approval. The reason is still left out. Hosts can
  mute either channel with the `leave.team_notice` matrix row.
- **A blocked location holds the punch.** Browsers ask for location once;
  after a "Don't allow" every later punch was filed without GPS and
  flagged. The punch now waits and tells the employee to allow location,
  then tap again. Timeout and no-GPS devices still punch (and flag).
- Team attendance board: "Fix / month" is now "Edit / half day", the
  screen where HR changes a marked day to a half day.

## [0.20.1] - 2026-10-03

Security fixes. No migration.

### Upgrading

Document numbers are now encrypted with Active Record Encryption. Rows
saved before this release are plain text, so the host needs
`config.active_record.encryption.support_unencrypted_data = true` to keep
reading them, and should re-save each `HrLite::Document` once to encrypt
the old numbers.

### Security

- **Nobody decides their own request.** A manager could approve their own
  leave, comp-off and attendance fixes, Finance its own expense claims, and
  anyone recording leave for someone else could record their own as
  approved. HR could verify or reject its own documents. All refused now.
- **Nobody edits their own records from the admin screens.** HR rewriting
  its own attendance, adjusting its own leave balance, or Finance verifying
  its own tax declaration is refused.
- **Document numbers are encrypted.** Aadhaar, PAN and passport numbers
  were stored in plain text and copied into audit diffs and the leadership
  audit email. Loans join the money tier for audit mail.
- **A rejected tax declaration no longer lowers TDS.**
- **Payroll CSVs defuse formulas.** Register and report cells that open
  with `=`, `+`, `-` or `@` are escaped, since names are staff-typed.
- **The payout register needs `payroll.export`**, not just
  `payroll.manage`.
- **The admin overview respects reach.** A team-scoped manager sees only
  the people they reach, not the whole company.
- **Expense receipts** take the same type and size rule as documents.

## [0.20.0] - 2026-10-01

Salary as CTC, and who is out today. No migration.

### Added

- **Fill from CTC.** The salary structure form takes an annual CTC, and
  "Fill from CTC" splits it: Basic is half the monthly CTC, HRA is 40% of
  Basic, the employer's PF and ESI are paid out of the CTC, and Special
  allowance takes the rest, rounding included. Nothing is saved until Save,
  which stores the lines shown; the CTC itself is never stored. A CTC too low
  for the split is refused. The form shows the monthly gross and CTC a
  structure works out to, and prefills the CTC on edit. Both use the rate
  card of the month the structure takes effect, and the typed CTC never
  reaches the audit log.
- **`SalaryStructure#breakup`** gives one month of a structure: earnings, the
  employee's PF, ESI and professional tax, the employer's PF and ESI, gross,
  CTC and in-hand, from the existing statutory calculators. ESI is decided on
  the salary that opened the ESIC period, as payroll does, and the yearly
  professional tax is summed month by month so a February top-up counts once.
- **My salary.** The salary slips page opens with the employee's current
  structure as a Monthly | Yearly table, a structure HR has saved for a later
  month ("New salary from …"), and earlier ones with their yearly CTC. Income
  tax stays on the slips. Slip release day does not hide the card.
- **Out today** on Home: everyone on approved leave today, by name, with the
  leave's dates (`01 Oct – 05 Oct`, or `01 Oct (half day)`), and a link to the
  Team board. The leave type is not shown, and staff who have left are not
  listed.
- **Team board** shows each leave's dates next to "On leave", and hovering a
  name on the board or on Out today reads "On leave: 30 Sep – 03 Oct".

### Fixed

- Form action buttons wrap on a narrow phone, so a third button no longer
  pushes the salary structure form sideways.

### Upgrading

No migration, no config.

## [0.19.0] - 2026-09-30

Each night closes the day. A missed check-out becomes a half day, and
employees can fix a recent missed punch themselves. No migration.

### Added

- **`HrLite::AttendanceCloseJob`**, scheduled by the host each night (a run
  before noon closes the previous day, so retries are safe). On a working
  day it checks out every punch still open at the day's end (23:59), marks the
  day `half_day` (payroll pays
  half and counts half as loss of pay), and emails the employee. Anyone who
  never checked in is emailed that the day is absent; no record is written.
  Weekends, holidays and approved leave (full or half day) are skipped. Run it
  once a day: a re-run emails the no-shows again.
- **Self-fix.** With `config.self_regularization = { within_days:, per_week: }`,
  a ticket that fills a missed punch on a working day, today or up to
  `within_days` back, is approved as soon as the employee submits it, for up to
  `per_week` days in a Monday–Sunday week. The punch is written the way an HR
  approval writes it, with the usual audit row, and nobody is notified. Older
  days, off days, fixes past the weekly limit, a change to a real punch, and a
  day HR already regularized or rejected go to HR as ordinary tickets; the
  flash says which happened. A check-out-only ticket for a day with no check-in
  stays pending for HR.
  `nil` (default) keeps HR as the only one who fixes punches. The ticket form
  states the rule when it is on.
- The Leaves page links "Record leave for someone" for anyone who can approve
  leave.
- The record-leave form says why somebody may be missing from the employee
  list (no HR profile yet). Leadership gets a link to set one up.

### Changed

- Approving a regularization ticket on a day the close job marked half day
  sets it back to present. A half day HR set on purpose stays.
- Approving a ticket for a month whose payroll run is in review adds a warning
  to that run, so the slip is recomputed before it is finalized.
- The admin overview and daily digest still count a day the close job checked
  out as a missing checkout.

### Fixed

- The sidebar, and the phone's More sheet, open scrolled to the current screen
  instead of the top. A Manage item such as Approvals is no longer below the
  fold.
- Page action buttons wrap on a narrow phone instead of running off the screen.

### Upgrading

Schedule `HrLite::AttendanceCloseJob` daily at `55 23 * * * Asia/Kolkata` in
your job scheduler (a run before noon closes the previous day). To let employees fix their own recent misses, set
`c.self_regularization = { within_days: 2, per_week: 2 }` in the initializer.
No migration.

## [0.18.0] - 2026-09-29

Salary follows leave. One migration (`paid_days` on leave requests, nullable;
existing rows read as fully paid).

### Changed

- **Leave beyond the balance is loss of pay, not refused.** On approval —
  applied by the employee or recorded by HR — the balance covers the leave's
  earliest working days in half-day steps (`paid_days`), and payroll cuts the
  rest at the month's gross divided by its calendar days. The balance is never
  overdrawn by it, so next month's accrual is not swallowed. Each unpaid day is
  cut in its own month when a leave spans two. The split is fixed at approval;
  correct it with the slip's LOP override while the run is in review.
- Comp-off is still refused past its earned credit.
- The monthly draft alert on the 1st goes to whoever runs payroll
  (`payroll.manage`), with email, instead of leadership — who cannot open it.

### Added

- The employee is told on applying how many days will be unpaid; the approver
  sees it on the request before approving.
- `config.slip_release_day` (1..28): employees see a published slip from that
  day of the following month, and the "slip ready" bell and email wait until
  then. `nil` (default) keeps today's behaviour. Needs an ActiveJob backend
  that runs scheduled jobs.

## [0.17.0] - 2026-09-29

Screens for the things other screens were waiting on. An audit of every HR
screen found four that could never show anything, because the rows they list
could only be created from a console. No migration.

### Added

- **Expense categories** (Settings → Expense categories, leadership). Until
  now nothing created one, so the claim form had no categories and every
  expense claim failed with "Category must exist". Add or edit name, monthly
  cap, receipt rule and active; untick Active to retire one (no delete —
  claims point at it).
- **One-off pay items** (Payroll → a run → One-off pay items, money tier): a
  bonus, incentive, arrears, reimbursement or one-time deduction for a person
  and month, carried by that month's computed slip. A month already paid
  refuses both adding and removing an item; the loan repayment line stays
  with the loan. Items are money-tier in the audit trail, so the leadership
  email no longer carries the amount.
- **Benefits admin** (Manage → Benefits, `benefit.manage`): add a benefit,
  enrol somebody with their dependants, end their cover. Employees' Benefits
  page was always empty before.

### Fixed

- **A manager could adjust anybody's leave balance.** The adjust action never
  asked whose balance it was. It now needs `leave.manage` reaching that person;
  the balances grid lists only people the viewer can see, and the adjust form
  shows only to someone who holds `leave.manage`.
- The professional-tax state picker on the salary structure form had no
  options.
- Sidebar links that led nowhere: the employee Approvals inbox shows only once
  an approval flow exists; Claims shows to whoever approves claims (Finance
  sees it, HR no longer lands on access denied); Profile is linked, and with it
  Resignation; both leave balance pages are linked.

## [0.16.0] - 2026-09-27

Employee ID cards, print requests through Ask HR, recording leave for
somebody, and notices that reach the right people. Two migrations, both
additive (`blood_group`/`emergency_contact` on profiles, `created_by_id` on
leave requests). New runtime dependency: `rqrcode`.

### Added

- **Employee ID card.** `/id_card` shows the card front and back; `/id_card/:user_id`
  lets anyone whose `profile.view` reaches that person open it to print. Print
  gives one CR80 (54 × 85.6 mm) face per page. The QR holds the company brand,
  address and phone as plain text — no URL, nothing to host.
- **ID photo.** The one field an employee edits on their own profile. JPG, PNG
  or WebP under 5 MB, content-sniffed; every change is audited.
- Blood group and emergency contact on the leadership employee form, encrypted
  like the other personal fields so the audit email reads `[changed]`.
- `config.company` may return `brand:` and `phone:`.
- **Request a printed ID card.** One tap on the card raises an Ask-HR request
  in the new `id_card` category. It needs a photo first, and only one can be
  open at a time. The desk opens the card from the request to print it;
  answering the request stamps "Issued" on the card.
- **Record leave for somebody.** Approvals → Record leave, for leave taken but
  never applied for. It is saved approved by whoever records it, keeps the
  balance check, stores `created_by_id`, and emails the employee — not the
  approvers. The employee is picked by typing a name or code.
- A new hire gets the Employee role with their profile, so Ask HR and
  Policies work from day one.
- **Publish policies and announcements.** Leadership (`policy.manage`) writes
  one at `/admin/policies`; every current employee gets an email and a bell.
  A policy asks to be acknowledged, an announcement does not, and reusing a
  title publishes the next version. The list shows who still has to
  acknowledge.
- **Holiday notices.** Adding a holiday tells everyone; a pasted list sends one
  notice, not one per line (new matrix row `holiday.published`).
- `config.notifications = ->(user) { { url:, unread: } }` puts a notifications
  link with the unread count in the HR shell. Off by default.

### Changed

- Notification defaults: a leave application and an Ask-HR request now EMAIL
  every approver / desk holder as well as belling them; the team "on leave"
  notice is a bell only, and is not sent at all for leave already over.
- Overlap and attendance errors on a leave request no longer say "you" — HR
  sees them too now.
- Employee codes are zero-padded to six digits, and the prefix may end in one
  hyphen — `ESA-` gives `ESA-000001`. Existing codes are left as they are.

## [0.15.0] - 2026-08-18

The screens for three features that shipped as tables nobody could reach. No
migration — the data layer was already there.

### Fixed

- **Documents, tax declarations and loans had no UI at all.** 0.13.0 and
  0.14.0 shipped their models, tables, payroll integration and an expiry job,
  and every one of them passed its specs — but there was no controller, no
  route and no view. An employee could not upload a passport, HR could not
  verify a PAN, and nobody could file an 80C declaration. Loans at least
  reached a payslip; the other two were unreachable rows.
- **A tax declaration 500ed when a real browser saved it.** The form posts a
  line for every section, because that is what a list of claimable things
  looks like, and the blank ones violated a NOT NULL amount. The specs had
  only ever posted the lines they filled in. Blank sections are now dropped,
  and clearing an existing amount withdraws that claim.
- `TaxDeclaration` and `ApprovalFlow` were missing `inverse_of` on their
  nested associations. The foreign key is not derived from the class name, so
  a nested item on an unsaved parent could not see it — every first save
  failed with "declaration must exist".

### Added

- **Documents.** Employees upload, see what is expiring and remove anything
  not yet verified; HR sees what is waiting, whose file is missing which
  category, and verifies or sends one back with a reason. Downloads go
  through the row's own `readable_by?` and every one is audited — a file
  leaving the building is the event worth recording.
- **Tax declarations.** A section-by-section claim the employee files
  themselves, replacing an admin typing one lump sum into the profile. HR
  records what the proof actually supported, which is often less than the
  claim. Until it is verified payroll deducts against the CLAIM: making
  somebody overpay tax all year because paperwork is slow is its own kind of
  wrong.
- **Loans.** Employees see what they owe and what comes out of the next
  payslip; the money tier records a loan, closes it, or cancels one that has
  not been deducted from yet. Cancelling after an instalment has been taken
  is refused — that money has already left somebody's salary.
- Nav entries for all three, employee and admin.

### Changed

- Verifying a document requires being able to OPEN it. Attesting to a scan
  you are not allowed to look at is not verification, and it keeps an
  Aadhaar with the money tier rather than with whoever happens to run HR.
- The spec suite deletes its sqlite file before every run. The role and
  rate-card migrations SEED rows, and seeds never overwrite what exists —
  right in production, wrong in a test database, where a leftover file kept
  yesterday's definitions and a change to `RoleSeeds` silently did not apply.

## [0.14.0] - 2026-08-18

The admin half, plus the two ends of employment that were still manual.
**Adds one migration.**

### Added

- **Admin screens for everything shipped since 0.11.0**: decide a claim and
  record the payroll month it was paid with, answer or hand on a help-desk
  request, hand out and take back an asset. The engine had all of this; there
  was no way to do any of it.
- **Assets.** One live holder at a time, enforced by a partial unique index —
  two open assignments would mean the laptop is in two places, which it is
  not. Assignments are append-only and record what condition it came back in,
  because "screen cracked" is the difference between an asset returned and an
  asset written off.
- **Joining and leaving checklists**, from templates. The joining list opens
  when a profile is created and the leaving list when an exit date is
  stamped — the checklist nobody remembers to start is the one that does not
  happen. Opening is idempotent, so adding a template later adds only what is
  new. A failure to build one can never stop an employee being created.
- Each step names the permission its owner should hold, so IT taking back a
  laptop and HR collecting a document are not the same person by accident.
- Permissions `asset.view`, `asset.manage`, `checklist.manage`.

### Why it matters

An asset that is never returned is a cost nobody notices, and access that is
never revoked is a security problem that outlives the employment. Both were
previously somebody's memory.

## [0.13.0] - 2026-08-18

The screens. No migration.

### Added

- **Employee self-service for everything built since 0.11.0**: claim an
  expense (with what is left of each cap shown before you type an amount),
  see what you are covered for, read and acknowledge a policy, ask HR a
  question and read the answer.
- **A reports hub** — headcount, joiners and leavers, leave balances,
  attendance and expenses — each with a CSV download, and each **scoped by
  the same permission that guards the screen its data comes from**. A report
  is not a side door into rows somebody cannot otherwise reach: a manager's
  headcount is their own team. The hub lists only the reports the reader can
  actually open, since a list of links that turn you away is worse than a
  short list.
- CSV downloads are audited, the same way the payout register is.

### Fixed

- **The reports hub locked Finance out of the expense report.** It inherited
  the operations gate, and Finance approves expenses but runs none of the
  operations screens. Found by writing the spec for it.

### Changed

- `.hrl-prose` for long-form policy text, capped at 68 characters a line — a
  policy read across the full width of a laptop is a policy nobody finishes.
- The demo sandbox seeds an expense claim, a benefit enrolment, a policy
  awaiting acknowledgement and an open HR request, so the new screens have
  something on them at first boot.

## [0.12.0] - 2026-08-18

The four things an employee had to leave the system to do. **Adds one
migration.**

### Added

- **Expenses**, with categories carrying a monthly cap and a receipt rule.
  The cap is checked when the claim is MADE, not at approval — telling
  somebody they are over it after a week of waiting is the wrong moment to
  find out. A claim awaiting a decision counts against the cap; a rejected
  one gives the room back.
- Expenses route through the approval engine from 0.9.0 rather than growing a
  fifth approve/reject. Configure a flow and a claim gets manager-then-finance
  for free. `reimbursed` is a separate state from `approved`, because agreeing
  to pay somebody and paying them are different days and the person waiting
  cares about the second one.
- **Benefits and enrolments.** Dependants are a COUNT, not a list — names and
  dates of birth of somebody's family are data this engine has no reason to
  hold, and holding them would mean protecting them.
- **An HR help desk**: raise, assign, resolve, with the answer going back to
  the person who asked instead of dying in somebody's inbox.
- **Policies, versioned.** Re-issuing asks everybody again, because an
  acknowledgement of v1 says nothing about v2 — that is the whole point of
  versioning it. Acknowledgements are `readonly?` once written: evidence that
  can be edited afterwards is not evidence. Clicking twice is not an error.
- Permissions for all four, granted to the roles that should hold them, and
  nine notification events.

### Changed

- `HrLite::Expense` is the second module on the approval engine, which is the
  first real test of the claim made in 0.9.0 that a new module gets
  multi-level approval without touching the engine. It did.

## [0.11.0] - 2026-08-18

Documents, and a tax declaration that is more than one number. **Adds one
migration.** Requires Active Storage on the host (`rails active_storage:install`).

### Added

- **`hr_lite_documents`** — there was nowhere to keep an employee's documents
  at all. Files attach through Active Storage, which content-sniffs via
  Marcel, so the type allowlist checks real bytes rather than what the client
  claimed. SVG and HTML stay out: both carry script and both render in a
  browser. 10 MB cap.
- **Visibility is a property of the row**, and an identity document defaults
  to the tightest setting rather than the convenient one — an Aadhaar, PAN,
  passport or bank mandate is money-tier by default, not HR's to browse. A
  default nobody thinks about is the one that leaks. An explicit choice always
  wins, which is why the column carries no default of its own.
- Verification with a named checker, and expiry with a job that warns at 30
  days and again at 7 — not daily, because a warning that arrives every day
  is one nobody reads by the third.
- **`hr_lite_tax_declarations`** and items, replacing
  `declared_annual_deductions`: ONE opaque figure an admin typed in, that
  nobody could see the makeup of, that the employee could not submit
  themselves, and that had nowhere to keep the proof. It is the number the
  whole year's TDS is projected from.
- Sections (80C, 80D, 80CCD(1B), 24(b), HRA), each with what was **declared**
  and what the proof actually **supported**. Until HR has looked, the declared
  figure stands — asking somebody to overpay tax all year because paperwork is
  slow is its own kind of wrong. Once verified, only the supported figure
  counts.
- The regime follows the declaration, because choosing one is a per-YEAR
  decision and the profile column cannot express that.
- Permissions `document.view`, `document.manage`, `tax.view`, `tax.manage`,
  granted to the roles that should hold them.

### Changed

- `SlipBuilder` reads the declaration when one exists for the run's financial
  year, falling back to the profile figure otherwise. A DRAFT declaration is
  ignored — a draft is not a claim.

## [0.10.0] - 2026-08-18

Payroll gets heads, arrears and loans. **Adds one migration.** Existing
payslips compute identically — every new head is opt-in data.

### Added

- **`hr_lite_salary_components`** — earning and deduction heads as DATA.
  Payroll knew exactly four earnings because they were columns on the salary
  structure, so a bonus, an incentive, an LTA or a reimbursement had nowhere
  to go but "other": one number on a payslip that should have said what it
  was for. Seeded with bonus, incentive, arrears, LTA, reimbursement, loan
  repayment and other-deduction; an install adds its own.
- Each head declares whether it is **prorated** (a bonus is not halved
  because somebody joined on the 16th), **taxable**, and whether it
  **counts toward the ESI gross** — a reimbursement is not a wage, and
  counting it could push somebody over the ceiling and out of cover.
- **`hr_lite_payroll_line_items`** — one-offs for a single month, including
  arrears after a backdated revision. Dated to the MONTH rather than the run,
  so deleting a draft and computing it again does not lose them. Refused on a
  month already published: that slip is immutable, and a later line would
  show on no payslip while quietly moving the year-to-date the TDS projector
  reads.
- **`hr_lite_loans`** and repayments. The outstanding balance is DERIVED from
  the repayments actually taken, never stored — a stored balance and a
  recomputed run disagree the first time somebody deletes a draft. The last
  instalment takes only what is left.
- Repayments are booked when a run is **finalized**, not at compute: a draft
  is recomputed as often as the operator likes, and each pass would otherwise
  take another instalment. Unlocking a run gives them back, and reopens a
  loan that had closed.

### Changed

- Branch coverage is now a **floor at 90%, not a ratchet**, with the reasoning
  written into `spec_helper.rb`. Its denominator grows with every subsystem,
  so ratcheting it charges each feature PR a tax for branches in files it
  never touched. Line coverage remains the ratchet at 100% overall and 90%
  per file — that is the gate that has actually caught defects.
- Paid down some of the branch debt named in 0.9.0: the status predicates
  across six models, the UAN format validation, and the holiday bulk-import
  paths (blank lines, an empty paste, a line that cannot be read).

## [0.9.0] - 2026-08-18

A reusable approval engine. **Adds one migration** (flows, steps, approvals,
delegations). Nothing changes for a module until a flow is configured for it,
which is what lets the four existing ones migrate one at a time.

### Fixed

- **Cancelling a leave request left its approval sitting in somebody's
  inbox.** Found by the coverage floor, which flagged `cancel_all!` as
  unreachable — it was written and never called.

### Added

- `HrLite::ApprovalFlow` / `ApprovalStep` / `Approval` / `ApprovalDelegation`.
  A flow is "leave needs the manager, then HR". A step names its approver by
  RULE — manager, manager's manager, anyone holding a permission, or one named
  person — so a flow survives somebody leaving; the rule resolves against the
  subject when the request is raised.
- Multi-level, sequential routing, with a `unanimous` step for the rungs where
  everybody has to answer rather than the first person to look.
- **A rung nobody occupies is skipped**, not left waiting. An employee with no
  manager recorded would otherwise have a request no living person could
  decide.
- **Delegation.** "I am away until the 14th — Priya decides for me." The
  approval does not move; a stand-in may answer it, and the row records both
  who it was addressed to and who actually decided. Two hops, so a stand-in
  who is also away is covered, and a loop cannot hand somebody their own
  approvals back.
- **SLA and escalation.** A step may carry a deadline; `ApprovalEscalationJob`
  tells an approver once per overdue row, grouped into one message per person,
  and stamps the rows so a daily run does not nag daily. Escalation TELLS
  somebody — it does not reassign, because a decision made by somebody who
  never saw the request is worse than a late one.
- **One approval inbox** (`/approvals`) replacing four places to look. Employee
  tier: holding an approval is the authorisation, so a manager, a stand-in and
  a director reach the same screen and each sees only their own rows. It sits
  after Calendar in the nav — the phone tab bar shows the first four, and this
  screen is empty for anybody who is not an approver.
- `HrLite::Approvable` — opts a model in WITHOUT taking over what its decisions
  mean. `LeaveRequest` keeps its own `approve!`, including the balance lock;
  the concern only answers "is it this person's turn, and does their answer
  settle it". A settling decision runs the ordinary transition, so routing
  never becomes a second path that can drift from the first.

### Changed

- `LeaveRequest` is the first module routed. With no flow it behaves exactly
  as before, and somebody outside the current rung who holds `leave.approve`
  at `all` can still settle it outright — the routed path is the normal one,
  not the only one.
- Branch-coverage floor 90.8% -> 90.3%, deliberately, with the arithmetic
  written into `spec_helper.rb`: the engine added ~90 branches at once, and
  holding the percentage would have meant contriving specs for untouched
  files. Line coverage stayed at 100%.

### Not yet

- Comp-off, regularization and resignation still use their own single
  decision. They are declared approvable and migrate next, one release each.

## [0.8.0] - 2026-08-18

The deprecation 0.6.0 opened, closed. **Breaking** only for an install still
setting `config.legacy_tier_checks`; no migration.

### Removed

- **`config.legacy_tier_checks` and the pre-0.6.0 tier lambdas no longer
  decide access.** `HrLite.admin?`, `.leadership?` and `.superadmin?` read
  roles, full stop. Two of those lambdas matched the user's `email` — mutable,
  host-owned, unverified — and a host that kept the flag on kept that hole
  open.
- The flag is gone from the configuration object entirely, so an initializer
  that still sets it now fails loudly at boot rather than silently doing
  nothing. That is the intended way to find out.

### Changed

- `admin_check`, `leadership_emails` / `leadership_check` and
  `superadmin_emails` / `superadmin_check` remain on the configuration, and
  are now **migration input only**: the 0.6.0 upgrade migration reads them to
  derive role assignments. An install jumping 0.5.x → 0.8.0 in one step still
  needs them present for that migration to have something to read, which is
  why they were not deleted outright. Setting them on a current install has no
  effect on who can reach what.
- `HrLite.leadership_users` and `.admin_users` are one query over the grant
  tables. The legacy paths that instantiated every employee and ran a host
  lambda per row are gone.

### Upgrading

If you set `legacy_tier_checks = true`, delete that line. Before you do, open
the Roles screen and confirm the people who need access hold it — the 0.6.0
migration will have assigned them already unless you had turned the flag on
before it ran.

## [0.7.0] - 2026-08-18

Statutory figures stop being code. **Adds one migration** (rate cards and
professional-tax slabs) and seeds it from the figures the gem already
shipped — no number changes on upgrade.

### Fixed

- **Every state except Karnataka deducted ₹0 professional tax, silently.** PT
  is a state levy and only Karnataka had bands in code; every other state
  resolved to an empty slab list and deducted nothing, which is a wrong answer
  delivered confidently. Slabs are now per state and effective-dated, and a
  run whose employees sit in a state nobody has configured says so — once per
  state, not once per employee.
- **Adding a financial year needed a gem release.** Every April was a deadline
  the gem controlled and the company did not; 0.5.3 shipped a warning about
  exactly that. Cards are rows now, entered on a screen.
- A tax regime saved with an empty slab list validated on key presence and
  then taxed every salary at zero. Refused.

### Added

- `hr_lite_statutory_rate_cards` — PF, ESI and both regimes' slabs per
  financial year, effective-dated. A card must start on 1 April (a mid-year
  card would mean two slab sets inside one year, and the TDS projector works
  on an annual figure), and must carry every figure payroll reads — a card
  missing one fails at save time rather than half way through computing
  somebody's salary.
- `hr_lite_professional_tax_slabs` — per state, per date, with the February
  top-up the states that levy one need.
- A rate-card screen (money tier). Adding a year copies the newest card, since
  most years carry PF and ESI over untouched and move only the slabs — a blank
  form would invite retyping eight numbers that were already right.
- **Sign-off.** A card records who checked it and when, and payroll warns on
  every run computed against one nobody has confirmed. Ranked below the
  wrong-financial-year warning: bad figures matter more than missing paperwork.
- `rake hr_lite:statutory`, and `hr_lite:seed` copies the shipped figures in.

### Changed

- `StatutoryRateCard.for` reads the table, falling back to the shipped hash
  for a host that has upgraded the gem but not yet run `db:migrate` — payroll
  must not 500 on a missing table.
- Branch-coverage floor 90.5% -> 90.8%.

### Deferred

- **`config.legacy_tier_checks` and the pre-0.6.0 tier lambdas are still
  here.** 0.6.0 said they would go in this release. They have not: removing an
  access mechanism in the same release that rewrites where statutory figures
  live puts two unrelated upgrade risks in one step, and this release is
  otherwise purely additive. They go in **0.8.0**, on their own. If you are
  still relying on the flag, the 0.6.0 migration has already created the
  equivalent role assignments — turn it off and check the Roles screen.

## [0.6.0] - 2026-08-18

Access stops being three lambdas and becomes a role table. **Breaking**, with
an upgrade path that is designed not to be: the migration reads your own
configuration and lands everybody where they already were.

**Adds two migrations.** The first creates the role tables; the second seeds
the built-in roles and derives assignments from your existing email lists,
printing who it put where.

### Fixed

- **Any admin could approve anybody's leave.** Every admin screen gated on a
  tier and then acted on `Model.find(params[:id])`, so whoever could decide
  leave could decide everyone's. `manager_id` sat on the profile driving
  nothing but the org chart. There is now a Manager role at `team` scope,
  every list is narrowed through the relation, and every member action
  re-checks the row.
- **Two of the three tiers were a string match on `user.email`** — a mutable,
  host-owned, unverified column that each host had to remember never to let
  anybody edit. Roles are rows now.

### Added

- `HrLite::Permissions` — the declared vocabulary. A grant is a (role, key,
  scope) row, so an unknown key cannot be stored, and asking about one raises
  rather than quietly answering "no".
- `HrLite::Access` — resolves what somebody may do and whose rows it reaches,
  memoized per request. `can?`, `reaches?`, `visible_user_ids`,
  `scope_relation`.
- Controller helpers `hr_can?`, `hr_reaches?`, `hr_require_permission!`,
  `hr_require_reach!`, `hr_scope`.
- `HrLite.can?`, `HrLite.reaches?`, `HrLite.users_holding` for host code.
- A Roles screen (`/admin/roles`, behind `role.manage`) for grants and
  assignments. Built-in roles cannot be renamed or deleted, and the last
  person able to manage roles cannot be removed from the role that lets them.
- `rake hr_lite:roles`, and `hr_lite:seed` now seeds roles too.

### Changed

- `HrLite.admin?`, `.leadership?` and `.superadmin?` read off roles. They
  still exist because views, hosts and the notification fan-out call them.
- `config.legacy_tier_checks` (default `false`) hands authority back to the
  pre-0.6.0 lambdas for a host mid-migration. Honoured for one minor version;
  **removed in 0.7.0**.
- `HrLite.admin_users` is one query over the grant tables rather than
  instantiating every employee and asking.
- Branch-coverage floor 90% -> 90.5%.

## [0.5.3] - 2026-08-17

Correctness and traceability pass, ahead of the permissions work in 0.6.0.
**Adds one migration** — check constraints on every status column, plus an
index and foreign key on `hr_lite_designation_changes.appraisal_id`. It
refuses to run, naming the table and the offending values, if a live row
already holds a status no model declares.

### Fixed

- **Payroll ran silently on an out-of-date statutory card.** The lookup fell
  back to the newest card on or before the run month with no signal, so a run
  in a financial year the gem ships no card for computed PF, ESI, PT and TDS
  on the previous year's figures and said nothing. It still falls back —
  payroll cannot stop dead every 1 April — but `PayrollRunProcessor` now puts
  a warning naming both financial years at the TOP of the run's warnings, on
  every compute. Adding a year remains one new entry in
  `StatutoryRateCard::CARDS`; rates are never inferred forward.
- **A blank email could be granted the leadership tier.** `leadership_check`
  did not drop empty entries the way `superadmin_check` did, so one stray
  comma in `HR_LEADERSHIP_EMAILS` ("a@x.com,,b@x.com") put `""` on the list
  and any user whose email was blank or nil matched it. Both checks now share
  `HrLite.email_listed?`, which refuses a blank address against any list.
- Comp-off approval no longer reaches for a plural that cannot occur — a
  credit is 0.5 or 1 day and never more.

### Added

- **The money path leaves a trail.** Payroll compute, finalize, unlock and
  publish, every leave approval, rejection and cancellation, and the payout
  register download now write `AuditLog` rows. Previously a run could be
  computed, finalized, unlocked, edited and republished and the audit screen
  showed none of it.
  - These rows are written inside the same transaction as the change they
    describe and RAISE on failure, unlike the `Audited` concern, which stays
    best-effort for ordinary policy edits. A payroll transition nobody can
    account for afterwards does not happen at all.
  - Amounts are deliberately excluded — `audit_logs` is not encrypted. Rows
    record who moved a run, how far, and over how many people. Leave rows
    carry the approver's note and never the employee's own reason.
  - `HrLite::PayrollRun` and `HrLite::SalarySlip` join `MONEY_TIER_TYPES`, so
    payroll rows stay out of the leadership audit screen.
- `HrLite::AuditLog.record!` — the five-line `create!` that five call sites
  had each written out.
- `HrLite::FinancialYear` — the Indian FY (1 April) worked out in one place
  instead of three.

### Changed

- Statuses are enforced by the database. `update_column`, `update_all`,
  `insert_all` and console fixes can no longer write a value that no screen
  renders and no transition accepts.
- The suite enforces its own coverage: 100% line, 90% branch, 90% per file.
  The README claimed 100% and nothing checked it; switching the floor on found
  eight untested paths, including all three slip-override money guards (LOP
  above the days in the month, negative LOP, negative TDS) and the offboarding
  error path. All are covered now.
- `docs/PAYROLL.md` no longer lists ESI contribution-period lock-in as
  unmodelled — 0.5.2 implemented it.

## [0.5.2] - 2026-08-08

The rest of the audit that produced 0.5.1. **Adds three migrations** — they
run through the host's normal `db:migrate`; each table holds a handful of
rows per employee, so the builds are instant.

### Fixed

- **Payroll accepted a run for a month that had not ended.** Days that have
  not happened score as `upcoming`, which fed straight into payable days, so
  computing mid-month paid for every remaining day as if it had been worked —
  and finalizing froze that into immutable slips. `parse_month_param` made it
  easy to reach: a mangled month fell back to the current one.
- **ESI eligibility was re-decided every month.** ESIC contribution periods run
  April–September and October–March and eligibility holds for the whole
  period; a mid-period raise past the ceiling used to end coverage on the spot.
- **A mid-year install deducted no tax.** TDS projected the year only from
  slips this install produced, so earlier months — a previous employer, or the
  months before payroll was switched on — read as zero income and usually put
  the year under the rebate cap. `EmployeeProfile` gains `fy_opening_gross`
  and `fy_opening_tds`.
- Regularization now re-checks the approved-leave conflict at approval. Leave
  granted while the ticket waited made the fix a silent no-op, because
  full-day leave outranks any punch — while everyone was told attendance had
  been corrected.
- Admins can cancel leave. `cancellable_by?` always allowed it for approved
  leave that has not started, but no route reached it, so leave called off
  while someone was away could not be released and the quota stayed spent.
- One open resignation per person, one pending regularization per person per
  day, and one leave type carrying the comp-off flag are now enforced by
  partial unique indexes, not only by validations that race. Retiring the
  flagged comp-off type releases the flag so a replacement can take it.
- An employee whose resignation was already accepted can no longer file
  another, which would have overwritten the agreed exit date.
- `Audited` fires on commit. Firing inside the transaction announced changes
  to leadership that then rolled back — a failed onboarding mailed out a diff
  for a profile that was never saved.
- Slips record and show days outside the employment window, so a mid-month
  joiner's payslip adds up instead of looking short.
- The career page dates the current role from the change actually in force,
  not from a promotion recorded for next quarter.
- The org chart's reporting line stops at the first manager who has left; it
  used to skip them and promote everyone above a level, contradicting the
  tree below.
- Publishing no longer bells offboarded people at a page their revoked login
  cannot open. They still get the email.
- Leadership copies of employee-scoped notifications are named and point at a
  page leadership can open. "Your appraisal has been shared" linking to
  `/appraisals/7` was fanned out verbatim; the leadership copy also drops the
  rating, which is money-tier.

### Performance

- `LeaveBalance#used` builds one working calendar for the leave year instead
  of one per approved request — measured 11 queries down to 1 for five
  requests, and the admin balances grid multiplies that by employees × leave
  types.
- `HrLite.admin_users` starts from `employees_scope` rather than loading and
  instantiating every row in the users table on each admin notification.

## [0.5.1] - 2026-08-07

Bug-fix release from a full audit of the engine. No migrations, no
configuration changes required.

### Fixed

- **Every admin "Reject" button returned a 422.** The decision screens
  rendered one form pointed at the approve endpoint and retargeted the
  Reject button with `formaction:`. Rails binds the authenticity token to
  the form's own action and method (`per_form_csrf_tokens`, the default
  since `load_defaults 5.0`), so that token was never valid at the reject
  path. Comp-off, leave and regularization rejections could not be made
  from a browser at all. Each screen now renders separate Approve and
  Reject forms.
- **`PayrollRun#compute!` demoted any run — including a published one — to
  `draft`.** The `raise_unless` guard raised inside the method-level
  rescue, which then rewrote the status. Draft runs are deletable and the
  delete cascades over every salary slip. The guard now sits outside the
  rescue and the previous status is restored; a run stranded in
  `processing` is recoverable.
- **TDS was wrong on every slip from April to December**: months remaining
  in the financial year read `15 - month` instead of `16 - month`.
- TDS to-date counted published slips only, so a finalized-but-unpublished
  month projected as zero income; §115BAC marginal relief above the rebate
  cap was missing; a leaver's projection ran past their exit month.
- Net pay is floored at zero and the run warns when deductions exceed
  earnings. Review-stage LOP and TDS overrides are bounded.
- **A configured superadmin absent from `leadership_emails` was locked out
  of the money tier entirely.** `SuperadminController` no longer inherits
  the leadership check, and the Payroll nav item hangs off the money tier.
- Appraisal ratings and review text reached ordinary leadership through
  the audit screen and the `policy.changed` email; money-tier subjects are
  excluded from both.
- Accepting a resignation stamped an exit date, which hid the only control
  that revokes sign-in. The card stays, and access is revoked immediately
  when the last day has already passed.
- Onboarding created the login before validating the profile and outside
  any transaction, leaving orphaned role-bearing accounts behind.
- A backdated `DesignationChange` overwrote the current designation and
  pushed it to the host; only the newest row applies now.
- Editing a profile whose manager had exited silently cleared the
  reporting line, because the select offered no matching option.
- Leave: creation and approval use the same as-of date (future-dated
  requests on monthly accrual could be filed but never approved); approval
  locks the balance row rather than the request row; the stored adjustment
  has one locked write path; entitlement stops accruing at the exit date;
  the comp-off flag can be moved to a replacement leave type.
- Attendance: a check-out with no check-in is refused; clearing both times
  on a day with no punch no longer writes a bogus audit row or emails a
  removal that never happened; the punch card offers yesterday's check-out
  after midnight; `geo_status` is confined to what a browser can report.
- The overview board counts and lists comp-off and regularization, and the
  team attendance KPIs add up to the headcount again.
- One bad recipient no longer drops the rest of a notification fan-out.
- The slip PDF formats money like the web slip; amounts in words handle
  negatives and figures above ₹100 crore; professional-tax slabs gained an
  inclusive `from:` bound.

### Added

- A **More** tab on phones, opening a sheet with every nav item and every
  group the viewer is entitled to. Below 768px the left rail is hidden and
  the tab bar holds five items, so the rest of the app — including all
  admin, leadership and payroll screens — was unreachable.
- Confirmation prompts that actually run. The engine ships no Turbo, so
  its `data-turbo-confirm` attributes were inert and destructive buttons
  fired on the first click. A small script reads the same attribute and
  stands aside when a host does load Turbo.
- A retry policy on the engine's jobs, which had never inherited
  `ApplicationJob`.

### Documentation

- Reworked the README to open-source standard: a shields.io badge row, a table
  of contents, a per-feature usage guide (attendance and geolocation; leave,
  comp-off and regularization; payroll; kudos and @mentions; the notification
  bus), and sections for the recurring jobs, rake tasks and the install
  generator.
- Documented the leadership and superadmin (money) access tiers, and the
  `HR_LEADERSHIP_EMAILS` convention the generated initializer uses to keep the
  governing list out of a deploy.
- Filled gaps in `docs/CONFIGURATION.md`: the `superadmin_check`,
  `public_url_base`, `onboard_user`, `offboard_user` and `invite_url_for`
  keys, and the `resignation.*`, `employee.onboarded` and `payroll.draft_ready`
  rows of the notification matrix.

## [0.5.0] - 2026-07-20

### Added

- **Superadmin (money) tier** — `config.superadmin_emails`: only these
  people reach salary structures, payroll runs, slips administration,
  appraisals and promotions, or see salary/appraisal data on the
  employee page and the Payroll nav item. Ordinary leadership keeps
  governing people and policy. Empty list (default) = leadership keeps
  the money tier, exactly as before.
- **System-assigned employee codes**: prefix (Settings, default "EMP")
  + zero-padded sequence — EMP001, EMP002, … Forms no longer accept a
  code; changing the prefix starts a fresh sequence; explicitly-set
  codes (imports/seeds) are never overwritten.
- "New employee" button on the Employees screen.

## [0.4.0] - 2026-07-19

### Added

- **Org chart (`/org`)**: everyone-visible reporting tree (who reports to
  whom, names + designations + departments only — never salary or private
  data) plus each viewer's own reporting line labelled L1/L2/... Managers
  are set per employee by leadership ("Reports to"); reporting loops are
  rejected.
- **Configurable leave year** (`config.leave_year_start_month`, default 1):
  set 7 for a July–June leave year. Balances, accrual, the year-boundary
  split rule, carry-forward rollover and comp-off credits all follow it.
  Balance headings show "2026–27"-style labels for non-calendar years.
- **Joining-date proration, Keka-style**: entitlement accrues only from
  the month someone joins (joined on/before the 15th → that month counts;
  after → from the next month). Applies to monthly accrual AND
  yearly-upfront grants (upfront = remaining months × monthly rate).

### Changed

- `LeaveBalance#year` is now a LeaveYear key; `LeaveYearRolloverJob`
  defaults to the current leave year in the configured HR time zone
  (schedule it on the leave year's first day). The request-split
  validation message says "leave-year boundary".

### Upgrade notes

- **Set `leave_year_start_month` once, at install time.** Balance rows
  are keyed by leave year with no stored epoch — changing the start
  month on an install with existing balances silently reinterprets
  every row (carry, adjustments, comp-off credits) and miskeys
  historical requests. The setter validates 1..12 and accepts "7".
- **Joining-date proration applies to existing data.** Employees who
  joined partway through the CURRENT year previously showed the full
  year's accrual; from 0.4.0 they accrue only from their joining month,
  so their entitlement can drop (and, if they already used more, go
  negative). Where the old number was intended, add a one-off balance
  adjustment with a note.

## [0.3.0] - 2026-07-19

### Added

- **Comp-off requests**: employees request a credit for working a weekend
  or holiday; admin approval credits the comp-off leave type's balance
  (mark the type under Settings — seeds flag `CO`). New events
  `comp_off.requested/approved/rejected/cancelled`.
- **Regularization tickets**: forgot to punch? Employees propose the actual
  times with a reason; admin approval writes them onto the day's attendance
  record with the full regularization trail. New events
  `regularization.requested/approved/rejected/cancelled`.
- **Team board (`/team`)**: everyone-visible who's-in/who's-out for any
  date — punch times, leave badges, hours worked that day and that month.
- **Team leave notices**: approving a leave now bells + emails the whole
  team ("X is on leave …", matrix row `leave.team_notice`; reasons are
  never broadcast).
- Approvals screens grew Leaves / Comp-off / Regularization tabs with
  pending counts.

### Fixed

- Checkboxes rendered 100%-wide with misplaced labels (the bare
  `input[type]` width rule out-ranked `.hrl-field--check`); checkbox rows
  now size naturally and pick up the accent colour.
- Hardening from adversarial review: comp-off credits land in the year
  they can be spent (a December Sunday approved in January no longer
  strands the credit on last year's balance); the balance increment locks
  the balance row (no lost update when two admins approve concurrently);
  a partial unique index guarantees one live comp-off request per person
  per date; approval re-checks the calendar (StaleOffDay) after holiday
  edits; regularization approval refuses merges that would corrupt the
  record (checkout with no check-in, checkout before the genuine
  check-in) with the real reason surfaced to the admin, keeps GPS flags,
  and writes an AuditLog row like the manual fix path; tickets cannot
  target a day covered by approved leave; only one leave type can carry
  the comp-off flag; team notices skip exited staff; a host
  notification-matrix override pinned on an older version no longer
  silently drops events it doesn't know (defaults merge underneath).

### Changed

- `Seeds.run!` no longer re-flags CO as comp-off on every deploy (an
  operator disabling comp-off stays disabled); pre-0.3.0 installs run
  `Seeds.seed_comp_off_flag!` once or tick the box under Settings.

## [0.2.2] - 2026-07-19

### Fixed

- Link-styled controls were unreadable: the global `.hrl-body a` colour
  rule out-ranked component classes, so primary action links ("New
  structure", "New run", "Add office", "Apply", "Download PDF", active
  filter chips) rendered accent-on-accent with invisible text, and the
  side-nav links lost their muted colour. The rule is now wrapped in
  `:where()` (zero specificity) so every `.hrl-*` component wins.

## [0.2.1] - 2026-07-19

### Added

- Email-invite onboarding: leave the starting password blank and the
  welcome email carries a set-your-password link from the host's
  `invite_url_for` hook; `Notifications.publish`/`EventMailer.event`
  accept an absolute `link_url` for tokenized URLs. (Intended for 0.2.0;
  missed the merge window.)

## [0.2.0] - 2026-07-19

### Added

- Resignations: employees submit/withdraw from the portal; leadership
  accepts with a confirmed last working day that stamps the profile's
  exit date (payroll/attendance clip to it automatically).
- Onboarding: leadership creates the sign-in with the profile via the
  `onboard_user` hook (no self sign-up anywhere); offboarding stamps the
  exit date and revokes access via `offboard_user` — records are never
  deleted.
- `PayrollAutoDraftJob`: monthly automation that drafts + computes the
  previous month's payroll from attendance and notifies leadership for
  review; publishing stays human.
- Company logo (`company[:logo_url]`, data-URIs welcome) in the shell
  and on salary-slip PDFs.
- Keka-style left-rail navigation on desktop with grouped sections
  (My work / Team / Organisation); mobile keeps the bottom tab bar.
- New notification-matrix events: `resignation.*`, `employee.onboarded`,
  `payroll.draft_ready`.

### Fixed

- The auto-created settings row no longer emails leadership
  ("Someone created Setting" noise); real settings edits stay audited.

## [0.1.2] - 2026-07-19

### Fixed

- Slip PDF template no longer 500s when rendered by host code
  (`config.render_pdf`): amount-in-words is now a PORO
  (`HrLite::AmountInWords`), not a view helper, since engine helpers are
  not in scope under a host renderer. Caught live against a host app;
  regression spec renders the template through a bare controller.

## [0.1.1] - 2026-07-19

### Added

- `bin/demo`: one-command sandbox — fresh sqlite database, engine
  migrations from the gem, rich sample data (three persona tiers,
  attendance history, leaves, kudos, a published payroll run, a shared
  appraisal) and a click-to-sign-in persona picker.

### Fixed

- `hrl_money` Indian digit grouping (₹3,69,000.00 — previously mis-grouped).
- Layout `<title>` uses the configured company name instead of a
  hardcoded brand.

## [0.1.0] - 2026-07-19

Initial release.

### Added

- Attendance: geolocated check-in/out with office-radius flagging (never
  blocking), month grids, admin team day view and audited regularization.
- Leave: policy-driven types, hybrid live-computed balances, half-days,
  race-safe approvals, cancellations, holiday calendar with bulk paste,
  weekend policy (sun-only / sat-sun / 2nd-4th Saturday), company calendar.
- Payroll: versioned salary structures, date-keyed statutory rate card,
  PF/ESI/PT/TDS calculators, LOP-prorated runs with review overrides,
  publishable salary slips with PDFs and a payout register CSV. Money and
  identity PII encrypted at rest.
- Kudos wall with @mentions and badges.
- Appraisals (draft -> shared, permanent once shared) and promotions with a
  designation timeline and host sync hook.
- Three-tier access (employee / admin / configurable leadership), an event
  bus with per-event channel matrix (bell, email, leadership email/bell),
  daily leadership digest and an append-only audit trail.

[Unreleased]: https://github.com/kshtzkr/hr_lite/compare/v0.15.0...HEAD
[0.15.0]: https://github.com/kshtzkr/hr_lite/compare/v0.14.0...v0.15.0
[0.14.0]: https://github.com/kshtzkr/hr_lite/compare/v0.13.0...v0.14.0
[0.13.0]: https://github.com/kshtzkr/hr_lite/compare/v0.12.0...v0.13.0
[0.12.0]: https://github.com/kshtzkr/hr_lite/compare/v0.11.0...v0.12.0
[0.11.0]: https://github.com/kshtzkr/hr_lite/compare/v0.10.0...v0.11.0
[0.10.0]: https://github.com/kshtzkr/hr_lite/compare/v0.9.0...v0.10.0
[0.9.0]: https://github.com/kshtzkr/hr_lite/compare/v0.8.0...v0.9.0
[0.8.0]: https://github.com/kshtzkr/hr_lite/compare/v0.7.0...v0.8.0
[0.7.0]: https://github.com/kshtzkr/hr_lite/compare/v0.6.0...v0.7.0
[0.6.0]: https://github.com/kshtzkr/hr_lite/compare/v0.5.3...v0.6.0
[0.5.3]: https://github.com/kshtzkr/hr_lite/compare/v0.5.2...v0.5.3
[0.5.2]: https://github.com/kshtzkr/hr_lite/compare/v0.5.1...v0.5.2
[0.5.1]: https://github.com/kshtzkr/hr_lite/compare/v0.5.0...v0.5.1
[0.5.0]: https://github.com/kshtzkr/hr_lite/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/kshtzkr/hr_lite/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/kshtzkr/hr_lite/compare/v0.2.1...v0.3.0
[0.2.1]: https://github.com/kshtzkr/hr_lite/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/kshtzkr/hr_lite/compare/v0.1.2...v0.2.0
[0.1.2]: https://github.com/kshtzkr/hr_lite/compare/v0.1.1...v0.1.2
[0.1.1]: https://github.com/kshtzkr/hr_lite/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/kshtzkr/hr_lite/releases/tag/v0.1.0
