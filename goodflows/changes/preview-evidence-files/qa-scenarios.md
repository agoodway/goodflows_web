---
format: qa-scenarios/2
source: intent
change: "preview-evidence-files"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "Text, JSON and video evidence open on the page"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "Evidence files preview in a dialog"
        implied: true
      - capability: "change-request-dashboard"
        requirement: "Details show the run result of the scenario"
        implied: true
  - id: 2
    name: "Uploaded markup stays text and long files are cut"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "Text previews are inert and bounded"
        implied: true
  - id: 3
    name: "The download icon saves the file"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "Members download verify run evidence from the dashboard"
        implied: true
  - id: 4
    name: "The file list fits a phone"
    priority: should
    covers:
      - capability: "change-request-dashboard"
        requirement: "Details show the run result of the scenario"
        implied: true
  - id: 5
    name: "A preview survives a storage failure"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "Text previews are inert and bounded"
        implied: true
---

# QA: preview-evidence-files

Run these against an isolated server with an object store, signed in as `user@example.com`. The project has a change request whose counted verify run lists the files each scenario names as its evidence. Scenario 1's result lists its evidence in this order: `rows.txt`, `api.json`, `shot.png`, `data.csv`, `clip.webm`, `trace.zip`.

## Scenarios

### 1. Text, JSON and video evidence open on the page (Must)

1. Expand the scenario's details row on the change request page.
   - Expect: `shot.png` shows as a thumbnail, and `rows.txt`, `api.json`, `data.csv`, `clip.webm` and `trace.zip` show by file name, each with a download link.
2. Open `api.json` from its name.
   - Expect: a dialog shows its JSON on several indented lines, with `b` before `a`, and the page URL has not changed.
3. Step backward and forward through every file in the dialog.
   - Expect: it shows `shot.png`, `rows.txt`, `api.json`, `data.csv` and `clip.webm` in that order and never `trace.zip`; `data.csv` shows as text and `clip.webm` loads as a video with no error.
4. Close the dialog with Escape.
   - Expect: the details row is still open, and `trace.zip` has a download link and no control that opens a preview.

### 2. Uploaded markup stays text and long files are cut (Must)

1. Open `page.html`, which holds `<script>window.pwned = 1</script><b>hi</b>`.
   - Expect: the dialog shows that source, the dialog holds no `b` element from the file, and `window.pwned` is undefined.
2. Open `long.txt`, 300,000 bytes of `a` followed by `TAIL`.
   - Expect: the preview has at most 262,144 characters of the file, does not contain `TAIL`, and says the file is cut off.
3. Open `binary.txt`, uploaded as `text/plain` with a NUL byte in it.
   - Expect: a message says it is not text, and no file content shows.
4. Open `nested.json`, valid JSON of 50,000 `[` followed by 50,000 `]`.
   - Expect: the preview shows the file on one line within 10 seconds, and the server still answers the next request.

### 3. The download icon saves the file (Must)

1. As a signed-in member, request the address of the download icon of `rows.txt` and read the redirect without following it.
   - Expect: status 302 to the object store.
2. Follow the redirect.
   - Expect: `Content-Disposition` is an attachment named `rows.txt`, and the bytes have the artifact's declared SHA-256.
3. Do the same for an artifact whose file name is `a"; filename=x.html`.
   - Expect: the header is an attachment whose decoded file name is the whole original name, with no second plain `filename` parameter.
4. Request the download route for `rows.txt` at its plain address, with nothing added to ask for an attachment.
   - Expect: status 302, and the followed answer has no `Content-Disposition` attachment.
5. Read the page's HTML with the dialog open on `rows.txt`.
   - Expect: it holds no `X-Amz-Signature`.

### 4. The file list fits a phone (Should)

1. Open the details row at 400px wide.
   - Expect: the page does not scroll sideways, and every name in the file list can be read in full.

### 5. A preview survives a storage failure (Must)

Run this last: it ends the run's object store process and leaves the server running.

1. End the object store process, whose id is `GF_STORE_PID` in the run's `instance.env`, then open `rows.txt`.
   - Expect: a message says the preview could not be loaded, and no file content shows.
2. Close the dialog, then close and reopen the details row.
   - Expect: the row still lists the files.
