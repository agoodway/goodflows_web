## ADDED Requirements

### Requirement: Evidence files preview in a dialog
Refs: D1, D3, D4, D11, G1, G2
In a scenario's details row, each unexpired image, video or text artifact SHALL open in one dialog on the page. The dialog SHALL step through that scenario's previewable artifacts in the order the details row lists them, with its previous and next controls and with the left and right arrow keys, except that the arrow keys do not step away from a video. Text artifacts are those whose content type is `text/*`, JSON, XML, YAML or another text format, and those stored as `application/octet-stream` whose file extension names a text format. No other artifact SHALL have a preview.

### Requirement: Text previews are inert and bounded
Refs: D5, D6, D7, D9, A1, G1
A text preview SHALL show the file's characters as text and MUST NOT render or run markup in it. It SHALL show at most the first 262,144 bytes and say so when the file is longer. A complete, valid JSON file, one stored with a JSON content type or as `application/octet-stream` with the extension `.json`, SHALL be indented by changing only its whitespace, or show as uploaded when nesting could make its indented text longer than 1,048,576 bytes; the server MUST NOT build text longer than that. A file is not text when the part read holds a NUL byte; other bytes that are not UTF-8 show as replacement characters. A file that is not text, and a file the object store does not return, whether it refuses or stops answering, SHALL get a message in place of the text, and the page SHALL keep working meanwhile. Text that arrives after the reader moved to another file MUST NOT show. The preview MUST read only an unexpired artifact of a `final` run of the page's project.

## MODIFIED Requirements

### Requirement: Details show the run result of the scenario
Refs: D8, G2
The details row SHALL show, from the verify run the row's result came from, the result's failed step as `Failed at <step>` and its reason when either is set, and each artifact the result lists as evidence, unexpired images first and then the others, each group in evidence order, an image with the last segment of its path and any other with its whole path. An artifact whose object exists SHALL link to its download; an expired artifact MUST show `Expired` and no link. When the row has no result from a counted run, the details row SHALL say that no verify run result exists for the scenario.

#### Scenario: Failed scenario with evidence
- **WHEN** diff scenario `retry-backoff` failed in run `3b9e…` with failed step `3`, reason `Banner read "Saved"` and evidence `shot-3` (`image/png`, 120,000 bytes)
- **THEN** its details row shows `Failed at 3`, the reason, and `shot-3`'s file name, linking to its download

#### Scenario: Expired evidence
- **WHEN** a result's evidence artifact was deleted by retention
- **THEN** the artifact is listed with `Expired` and no download link

#### Scenario: No counted run
- **WHEN** the intent set is graded but no counted verify run grades it
- **THEN** each intent scenario's details row shows its text and says no verify run result exists for it

#### Scenario: Merged change request
- **WHEN** a member opens a details row on merged change request 43 whose stored verdict used run `3b9e…`
- **THEN** the row shows the text of the version and the result details of run `3b9e…` from the stored verdict

### Requirement: Members download verify run evidence from the dashboard
Refs: D2, D10
`GET /dashboard/accounts/:account_slug/projects/:slug/verify-runs/:run_id/artifacts/:artifact_id` SHALL redirect a signed-in member of the account to a short-lived presigned download URL for that artifact of a `final` run. The download links on the page SHALL make the object store serve the file as an attachment named by the last segment of its path, and no path may add to or end that header's file name. The route's plain address SHALL let the browser show the file. Presigned URLs MUST NOT appear in the detail page's HTML.

#### Scenario: Download evidence
- **WHEN** a member follows the download link of artifact `shot-3` of final run `3b9e…`
- **THEN** the server redirects to a presigned URL whose object has the artifact's declared SHA-256
