---
format: qa-scenarios/2
source: intent
change: "add-login"
specs: "uncommitted"
review: null
scenarios:
  - id: 1
    name: "A person signs in"
    priority: must
    covers:
      - {capability: "auth", requirement: "Sign in", implied: true}
---

# QA: add-login

## Scenarios

### 1. A person signs in (Must)

Why: Nobody can use the app without it.

1. Open the sign-in page and sign in.
   - Expect: The dashboard shows.

## Regression checks

- None.
