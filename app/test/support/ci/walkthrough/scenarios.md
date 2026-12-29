---
format: qa-scenarios/2
source: diff
branch: "feature"
base: "main"
revision: "1234567"
review: null
scenarios:
  - id: 1
    name: "The page opens"
    priority: must
regressions: []
---

# QA: feature

## What changed

A page.

## Setup

- Run: start the app

## Checklist

- [ ] 1. The page opens (Must)

## Scenarios

### 1. The page opens (Must)

Why: Nobody can use the page without it.

1. Open the page.
   - Expect: It shows its title.

## Regression checks

- None.
