---
format: goodflows-change/2
id: preview-evidence-files
size: small
door: two_way
capabilities: [change-request-dashboard]
depends_on: []
goals:
  - {id: G1, text: "A reviewer reads a scenario's text and JSON evidence on the change request page, the way they already view its screenshots"}
  - {id: G2, text: "The evidence files of a scenario are easier to scan and tap"}
non_goals:
  - {id: N1, text: "Previews on other pages, such as a stored change's artifacts"}
  - {id: N2, text: "Previews of archives, PDFs and other binary files"}
  - {id: N3, text: "A message of our own for an image or video the browser cannot load"}
anti_goals:
  - {id: A1, text: "An uploaded file that runs script or renders its HTML in the dashboard"}
decisions:
  - id: D1
    question: Which files besides images preview in the browser?
    answer: "Text and JSON"
    by: user
    why: "Asked for in the request: common file types like text and JSON"
    rejected: []
  - id: D2
    question: What does the download icon do?
    answer: "It saves the file"
    by: user
    why: "Asked for after trying the preview: the icon opened text files in the tab"
    rejected: []
  - id: D3
    question: Do videos preview too?
    answer: "Yes, video/* plays in the dialog"
    by: agent
    why: "The CLI uploads .webm and .mp4 recordings with these types, and a reviewer otherwise has to leave the page to watch one"
    rejected: ["text and JSON only"]
  - id: D4
    question: Which files count as text?
    answer: "text/*, JSON, XML, YAML and similar text types, and files stored as application/octet-stream whose extension is a known text one, such as .csv, .yaml or .diff"
    by: agent
    why: "The CLI labels only a few extensions and uploads the rest as application/octet-stream"
    rejected: ["trust the content type alone"]
  - id: D5
    question: How do HTML and Markdown files show?
    answer: "As their source text"
    by: agent
    why: "Evidence is untrusted input, and its source is what the run recorded"
    rejected: ["render sanitized HTML"]
  - id: D6
    question: How much of a text file does a preview show?
    answer: "The first 256 KB, saying so when the file is longer"
    by: agent
    why: "An artifact may be many megabytes, and the text goes through the page's live connection"
    rejected: ["no limit", "refuse files over the limit"]
  - id: D7
    question: How does the text reach the page?
    answer: "The server reads it from the object store after checking the project, the run and the artifact"
    by: agent
    why: "The server checks access and enforces the size limit on every read, and the preview does not depend on the bucket's CORS rule"
    rejected: ["fetch from the browser through a presigned URL"]
  - id: D8
    question: Does the details row show an artifact's content type and size?
    answer: "No. The requirement drops them, as the page did when thumbnails were added"
    by: agent
    why: "The durable requirement asks for both, but DESIGN.md and the page's tests already leave them out"
    rejected: ["show them again"]
  - id: D9
    question: What about a JSON file that grows too much when indented?
    answer: "It shows as uploaded when nesting could take its indented text past 1 MiB"
    by: agent
    why: "Deeply nested JSON grows quadratically when indented, so a 256 KB file could take gigabytes of server memory"
    rejected: ["indent every valid file"]
  - id: D10
    question: Does Open original still let the browser render an HTML file?
    answer: "Yes, unchanged: it opens on the object store's origin, not the dashboard's"
    by: agent
    why: "It works this way today, the page's sign-in cookies do not reach that origin, and a reviewer may want to see a rendered report"
    rejected: ["serve HTML and SVG as attachments, as stored change artifacts are"]
  - id: D11
    question: What do the arrow keys do while a video shows?
    answer: "They seek in the video and do not change the file"
    by: agent
    why: "The same keys seek in a video player, so stepping would lose the reader's place"
    rejected: ["always step"]
links:
  threads: ["https://ampcode.com/threads/T-d6f00ac6-356b-4ffe-baf1-1d1b0f0d5cfa"]
left_to_builder:
  - "How a download link asks the route for an attachment, as long as the route's plain address still serves the images and videos on the page"
  - "Layout of the file list, as long as each file has its own target of at least 24px and the page does not scroll sideways at 400px"
  - "Wording of the loading, cut-off, not-text and failed-load messages; each names the problem and what to do next"
  - "How each requirement is tested, as long as breaking the behavior of any Must scenario fails an automated test"
---

## Why

Reviewing a scenario's evidence means leaving the change request page for every text and JSON file. On an iPad the download icon replaces the page with the file. Screenshots already open in place, so the other files should too.

## Context

A scenario's details row on the change request page shows image evidence as thumbnails that open a dialog, and lists other files as names with a download icon. The icon links to a members-only route that redirects to a presigned URL with no attachment header, so the browser shows any type it can. The route also serves the images on the page.

The code for this change was written and tried in a preview before the change was planned.

## Approaches

- One dialog for every previewable file, stepping through the images and then the files. Picked: it reuses what reviewers know from screenshots.
- Expanding a file inside the row. A long log would push the rest of the scenarios down the page.
- Opening files in a new tab. It needs no preview code, but the reviewer loses their place and JSON stays unformatted.
