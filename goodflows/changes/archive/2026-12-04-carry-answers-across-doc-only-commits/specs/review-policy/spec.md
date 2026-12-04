## ADDED Requirements

### Requirement: Ignored evidence paths also decide whether review answers carry
Refs: D6, D1
`evidence.ignore_paths` and the built-in ignore paths SHALL also decide whether review answers carry to a new head, as `change-request-review` "Answers carry across commits that touch only goodflows docs and ignored paths" requires. The OpenAPI descriptions of `evidence.ignore_paths` in the policy document and of `builtin_ignore_paths` in the policy version SHALL say so.
