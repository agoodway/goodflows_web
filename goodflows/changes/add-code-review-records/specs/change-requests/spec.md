## MODIFIED Requirements

### Requirement: JSON upload bodies are strict
Refs: D15
JSON bodies on change request routes MUST follow the workflow-run upload rules: a body over a server-configured limit (default 16 MiB for Git facts, 1 MiB for scenario sets, 2 MiB for code reviews, 64 KiB otherwise) returns `413`, a non-JSON Content-Type or a Content-Encoding other than `identity` returns `415`, malformed JSON returns `400`, and duplicate keys, U+0000 in a string, non-integer numbers, and integers above 2^53-1 return `422`. Validation errors MUST NOT echo submitted values.

#### Scenario: Duplicate key
- **WHEN** a Git facts document contains the key `head` twice
- **THEN** the API responds `422` with `has a duplicate key` on `body` and stores nothing

#### Scenario: Oversized Git facts
- **WHEN** a client declares a Content-Length one byte over the Git facts limit
- **THEN** the API responds `413` without reading the body and stores nothing

#### Scenario: Oversized scenario set
- **WHEN** a client uploads a scenario set body of 1,048,577 bytes
- **THEN** the API responds `413` and stores nothing

#### Scenario: Malformed JSON
- **WHEN** a client creates a change request with the body `{`
- **THEN** the API responds `400` and stores nothing
