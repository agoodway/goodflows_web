## MODIFIED Requirements

### Requirement: Create a draft release
Refs: G2, D4, D26
`POST /api/v1/projects/:project/releases` SHALL take a strict JSON body with `version`, `commit`, optional `notes` and `files` (a list of `name`, `size`, `sha256`, `content_type`), store a `draft` release with those files, and respond `201` with the release and `uploads`: for each file its `name`, a presigned `upload_url`, the `upload_headers` the PUT must send, and `upload_url_expires_at`. `version` MUST NOT be `latest` in any letter case (`latest`, `LATEST`, `Latest`), enforced in release creation validation. An invalid or reserved field, more than 100 files, two files with the same name, or a size outside 1 to 5,368,709,120 bytes MUST be `422` naming the field. A body with files when no object store is configured MUST be `503`; a release with no files needs no store.
