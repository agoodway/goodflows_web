---
paths:
  - "app/lib/good_flows_web/live/user_live/registration.ex"
  - "app/lib/good_flows/accounts/user.ex"
  - "app/lib/good_flows/accounts/user_notifier.ex"
  - "app/test/good_flows_web/live/user_live/registration_test.exs"
  - "app/lib/good_flows/accounts.ex"
  - "app/lib/good_flows_web/live/user_live/confirmation.ex"
  - "app/lib/good_flows_web/controllers/user_session_controller.ex"
  - "app/test/good_flows_web/live/user_live/confirmation_test.exs"
  - "app/lib/good_flows_web/controllers/dashboard_redirect_controller.ex"
  - "app/lib/good_flows/account_context.ex"
  - "app/lib/good_flows_web/components/layouts.ex"
  - "app/lib/good_flows_web/live/user_live/login.ex"
  - "app/lib/good_flows_web/controllers/page_html/home.html.heex"
  - ".agents/skills/verify-goodflows/features/registration.md"
---

# Registration

A visitor creates a user with just an email address, which also gives them their own account. They receive a confirmation link by email, and are confirmed and signed in when they open it and choose a confirm button.

## Sub-features

- `register-submit` creates an unconfirmed user and flashes `An email was sent to <email>, please access it to confirm your account.`
- `register-validate` shows `must have the @ sign and no spaces` as the visitor types an invalid email, and `has already been taken` after submitting a registered one.
- `register-confirm` confirms and signs in the new user from the mailed `/users/log-in/<token>` link.

## How to get to it (user POV)

- Choose `Register` in the header of `/` while signed out.
- Open `/users/register`.
- Follow the `Sign up` link on `/users/log-in`, or `Create an account` (`#home-register-link`) on `/`.

## Driving it with control-goodflows

Preconditions:

- Baseline state. The browser session is signed out (`$C browser close` first if an earlier recipe signed in).
- No user exists with the email used, such as `verify-<RUN_ID-lowercased>@example.com`.

- **Open the form.** Run `$C browser open "$GF_URL/users/register"`, `$C browser set viewport 1280 800 2`, and `$C browser wait '#registration_form'`. The form has one `Email` textbox (`#user_email`) and a `Create an account` button.
- **Invalid email.** Run `$C browser fill '#user_email' "not-an-email"`. Without a submit, the form shows `must have the @ sign and no spaces`.
- **Duplicate email.** Run `$C browser fill '#user_email' "user@example.com"` and `$C browser click '#registration_form button'`. The URL stays `/users/register` and the form shows `has already been taken`.
- **Register.** Fill the new email and submit. Run `$C browser wait --url '**/users/log-in'`. `$C browser get text '#flash-info'` reads `An email was sent to <email>, please access it to confirm your account.`
- **Stored user.** Run `$C db "select email, confirmed_at is null from users where email = '<email>'" registration/db-user-before.txt`. One row ends in `|t` (unconfirmed).
- **Confirm.** Open `$GF_URL/dev/mailbox` and choose the message with subject `Confirmation instructions`. Read its link with `$C browser get attr 'a[href*="/users/log-in/"]' href` and open it with `localhost` replaced by `127.0.0.1`. The heading reads `Welcome <email>`. Choose `Confirm and log in only this time`. The browser lands on `/`, `#flash-info` reads `User confirmed successfully.`, and the header has a `/users/log-out` link. The same `db` query now ends in `|f`.
- **Own account.** Open `$GF_URL/dashboard`. The browser lands on `/dashboard/accounts/<local-part>-<6 hex>`, the account named after the email's part before `@`, which the new user owns.
- **Used link.** Open the same confirmation link again. The browser lands on `/users/log-in` and `#flash-error` reads `Magic link is invalid or it has expired.`
- **Proof.** Keep screenshots of the duplicate error, the post-submit flash, the mailbox message, the confirmed state, and the account dashboard, plus both `db` files.

## Gotchas

- In `/dev/mailbox` the message body loads after the subject is chosen. Wait for `a[href*="/users/log-in/"]` before reading the link.
- Registration does not ask for a password. Do not look for a password field.
- The confirmation page's buttons say `Confirm and stay logged in` and `Confirm and log in only this time`, not the `Log me in` labels of an existing user's magic link.
- The mailbox lists every message the server sent this run, including sign-in mail. Choose the message by its subject, `Confirmation instructions`, before reading the link.
- Mailed links use `localhost`. Replace it with `127.0.0.1`, or the confirmation signs in a separate cookie jar.
- Registration creates the user's own account, so `/dashboard` never shows the no-accounts flash for a newly registered user. The slug's hex suffix is random; match it with `**/dashboard/accounts/*`.
- The mailbox is in memory and resets when the server restarts.
- `has already been taken` appears only after submit; typing a registered email shows no error.
