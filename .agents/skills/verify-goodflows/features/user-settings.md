---
paths:
  - "app/lib/good_flows_web/live/user_live/settings.ex"
  - "app/test/good_flows_web/live/user_live/settings_test.exs"
  - "app/lib/good_flows_web/controllers/user_session_controller.ex"
  - "app/lib/good_flows_web/user_auth.ex"
  - "app/lib/good_flows/accounts.ex"
  - "app/lib/good_flows/accounts/user.ex"
  - "app/lib/good_flows/accounts/user_token.ex"
  - "app/lib/good_flows/accounts/user_notifier.ex"
  - "app/test/good_flows/accounts_test.exs"
  - "app/test/good_flows_web/user_auth_test.exs"
  - "app/lib/good_flows_web/components/layouts.ex"
  - "app/lib/good_flows_web/components/layouts/dashboard.html.heex"
  - "app/lib/good_flows_web/router.ex"
  - ".agents/skills/verify-goodflows/features/user-settings.md"
---

# User settings

A signed-in user who logged in within the last ten minutes opens Settings and changes the email address or the password they log in with. A new email takes effect only after they open the confirmation link mailed to the new address. A new password takes effect at once, signs out their other sessions, and keeps this browser signed in.

## Sub-features

- `settings-open` opens `/users/settings` with the heading `Settings`, an `Email` panel (`#email_form`, button `Change email`), and a `Password` panel (`#password_form`, fields `New password` and `Confirm new password`, button `Save password`).
- `settings-sudo` sends a user whose last login is more than ten minutes old to `/users/log-in` with `You must re-authenticate to access this page.` A signed-out visitor gets `You must log in to access this page.`
- `settings-email-validate` shows `must have the @ sign and no spaces` while typing an invalid email, and `did not change` after submitting the current one.
- `settings-email-request` flashes `A link to confirm your email change has been sent to the new address.` and mails `Update email instructions` to the new address. The email does not change yet.
- `settings-email-confirm` changes the email from the mailed `/users/settings/confirm-email/<token>` link, back on `/users/settings` with `Email changed successfully.` A used or unknown link gives `Email change link is invalid or it has expired.`
- `settings-password-validate` shows `should be at least 12 character(s)` and `does not match password` as the user types.
- `settings-password-change` saves the new password, returns to `/users/settings` signed in with `Password updated successfully!`, and the old password no longer signs in.

## How to get to it (user POV)

- Choose `Settings` in the header of `/` after signing in.
- On the dashboard, choose `Settings` under `// You` in the sidebar, or open the `Your account` menu and choose `Settings`.
- Open `/users/settings`.

## Driving it with control-goodflows

Preconditions:

- Baseline state, and `$C login` succeeded less than ten minutes ago. Run `$C login` again before each block below if time has passed.
- `NEW=settings-verify-<RUN_ID-lowercased>@example.com` names no existing user, including the one [Registration](./registration.md) creates in the same run.
- The recipe changes the seeded user's email and password and then changes both back, so `$C login` and `$C doctor` keep working. If a step fails midway, the run database is disposable: run `$C cleanup` and launch again.

- **Open.** Run `$C browser open "$GF_URL/users/settings"` and `$C browser wait '#password_form'`. `$C browser snapshot -i` lists the `Email` textbox, the `Change email` button, the `New password` and `Confirm new password` fields, and the `Save password` button. `$C browser get value '#email_form input[name="user[email]"]'` prints `user@example.com`.
- **Email errors.** Run `$C browser fill '#email_form input[name="user[email]"]' "with spaces"`. Without a submit, `#email_form` shows `must have the @ sign and no spaces`. Then fill `user@example.com` and run `$C browser find role button click --name "Change email"`: the form shows `did not change`.
- **Request a change.** Fill `$NEW` and choose `Change email`. `$C browser get text '#flash-info'` reads `A link to confirm your email change has been sent to the new address.` `$C db "select email from users where email in ('user@example.com', '$NEW')" settings/db-email-before.txt` prints only `user@example.com`, and `$C db "select context, sent_to from users_tokens where context like 'change:%'" settings/db-change-token.txt` prints `change:user@example.com|$NEW`.
- **Confirm.** Open `$GF_URL/dev/mailbox` and choose `GoodFlows Update email instructions` (sent to `$NEW`). Read its link with `$C browser get attr 'a[href*="/users/settings/confirm-email/"]' href` and open it with `localhost` replaced by `127.0.0.1`. The browser lands on `/users/settings`, `#flash-info` reads `Email changed successfully.`, and the header shows `$NEW`. The first `db` query now prints only `$NEW`.
- **Used link.** Open the same link again. The browser lands on `/users/settings` and `#flash-error` reads `Email change link is invalid or it has expired.`
- **Change the email back.** Fill `user@example.com`, choose `Change email`, open the newest `GoodFlows Update email instructions` message in the mailbox (sent to `user@example.com`), and open its link the same way. `Email changed successfully.` shows, and the `db` query prints only `user@example.com`.
- **Password errors.** Run `$C browser fill '#password_form input[name="user[password]"]' "too short"` and `$C browser fill '#password_form input[name="user[password_confirmation]"]' "does not match"`. `#password_form` shows `should be at least 12 character(s)` and `does not match password`.
- **Change the password.** Fill both fields with `verify-new-password-1234` and run `$C browser find role button click --name "Save password"`. Run `$C browser wait --url '**/users/settings'`. `#flash-info` reads `Password updated successfully!` and the header still has `a[href="/users/log-out"]`.
- **Old and new password.** Run `$C browser close`, `$C browser open "$GF_URL/users/log-in"`, and `$C browser set viewport 1280 800 2`. Fill `#login_form_password` with `user@example.com` and `password1234password1234` and choose `Log in only this time`: `#flash-error` reads `Invalid email or password`. Then sign in with `$C browser fill '#login_form_password input[type=email]' "user@example.com"`, `$C browser fill '#login_form_password input[type=password]' "verify-new-password-1234"`, and `$C browser find role button click --name "Log in only this time"`. The header shows `a[href="/users/log-out"]`.
- **Change the password back.** Open `$GF_URL/users/settings`, fill both password fields with `password1234password1234`, and choose `Save password`. After `Password updated successfully!`, `$C browser close` and `$C login` succeed again, and `$C doctor` prints only `ok` lines.
- **Proof.** Keep screenshots with the GoodFlows header visible of both forms' errors, the email request flash, the mailbox message, `Email changed successfully.`, the used-link error, and `Password updated successfully!`, ARIA snapshots of `#email_form` and `#password_form`, and the `db` files.

## Gotchas

- Settings needs a login from the last ten minutes, including when opening the confirmation link. After that the page sends the user to `/users/log-in` with `You must re-authenticate to access this page.` even though they are signed in. Run `$C login` again; the recipe has no faster way to drive the timeout.
- `$C login` always uses `password1234password1234`. Between changing the password and changing it back it waits until it times out, so sign in by hand with the new password.
- Changing the password signs out every other session for the user, including other browser sessions of the same run. Run recipes that need a signed-in session after this one, or sign in again.
- The confirmation mail goes to the new address, not the current one, with the subject `Update email instructions`. The mailbox lists every message this run sent; pick the newest one by recipient.
- Mailed links use `localhost`. Replace it with `127.0.0.1`, or the link opens in a signed-out session and redirects to `/users/log-in` with `You must log in to access this page.`
- The email does not change until the link is opened. Requesting a change flashes the same text whether or not anyone will read the mail.
- `did not change` and an already-registered address's `has already been taken` appear only after submit; typing shows only the format error.
- Settings uses the plain site header, not the dashboard sidebar, so no sidebar item is highlighted here.
- The mailbox is in memory and resets when the server restarts.
