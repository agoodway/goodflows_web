---
paths:
  - "app/lib/good_flows_web/live/review_policy_live/**"
  - "app/test/good_flows_web/live/review_policy_live_test.exs"
  - ".agents/skills/verify-goodflows/features/review-policy-page.md"
---

# Review policy page

A member reads a project's review policy in the dashboard: the current version or any older one, its settings with the ones left at the default marked, the document as written, and the version history. The page only reads; owners and admins write new versions with `PUT /api/v1/projects/<slug>/review-policy`.

## Sub-features

- `policy-current` shows the current version (`#policy-version`), with `#default-policy-notice` when the project never wrote a policy, and the settings (`#policy-settings`), document (`#policy-document`) and history (`#policy-history`) panels.
- `policy-version` shows an older version with `?version=N` or the `Older`/`Newer` buttons (`#older-version`, `#newer-version`) and the picker (`#version-select`), with `#old-version-notice` linking back to the current version.
- `policy-not-found` sends a version the project does not have back to the current version with `Policy version N not found`.

## How to get to it (user POV)

- On a change request page, the `Policy version N` link in the verdict reasons.
- Open `/dashboard/accounts/<account-slug>/projects/<slug>/review-policy` directly.

## Driving it with control-goodflows

Preconditions:

- Baseline state, `$C login` succeeded, and a project, such as `web` created with `$C api project POST /api/v1/projects '{"slug":"web"}'` using a private key made in the dashboard while it showed Acme Corp.

- **Current version.** Run `$C browser open "$GF_URL/dashboard/accounts/acme-corp/projects/web/review-policy"`. The `h1` reads `Review policy`, `#policy-version` reads `Version 0`, and `#default-policy-notice` says the project never wrote a policy. The history panel links `…/review-policy?version=0`, under `/dashboard/accounts/acme-corp/`.
- **From a change request.** On a change request page of the project, the verdict reasons' `Policy version 0` link goes to `…/review-policy?version=0`.
- **Not found.** Open `…/review-policy?version=9`: it shows the current version and `$C browser get text '#flash-error'` reads `Policy version 9 not found`.
- **Proof.** Keep a screenshot of the page and an ARIA snapshot of `#policy-history`.

## Gotchas

- A fresh project has only version 0, so `#older-version` and `#newer-version` are both disabled. Driving `policy-version` needs a version 1 written with `PUT /api/v1/projects/<slug>/review-policy` by an owner's private key.
- The page reloads 500 ms after a project event, so a version written while it is open shows without a reload.
