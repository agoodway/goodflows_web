defmodule GoodFlowsWeb.Schemas.StoredChangePushRequest do
  @moduledoc "OpenAPI schema: a stored change push."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.{StoredChangeArtifact, StoredChangeSource}
  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangePushRequest",
    description: """
    The files of a `goodflows/changes/<id>/` directory and where they were pushed from.
    `files` maps each path to its text: `change.md` (required), `qa-scenarios.md`,
    `verification.md` and `specs/<capability>/spec.md` (`<capability>` one or more
    `/`-separated segments matching `[a-z0-9][a-z0-9-]*`), each path at most 512 bytes,
    at most 100 files and 2,097,152 bytes of text, and no U+0000. `change.md`'s front
    matter `id` must equal the change id in the URL. `base_version` is the latest version
    number the push was written against, 0 for a change with no version. `archive` true
    stores the build's final version: in `in_progress` or `in_review`, or in `done` while
    the latest version is not archived, with `verification.md`, the approved version's type
    and its `qa-scenarios.md`, or none when it has none. `artifacts` optionally declares the files under the
    change's `artifacts/` folder (at most 200, not counted toward the text limits); every
    `artifacts/<path>#sha256=<hex>` citation in `qa-scenarios.md`'s text must name one.
    """,
    type: :object,
    required: [:files, :source, :base_version],
    additionalProperties: false,
    properties: %{
      files: %Schema{type: :object, additionalProperties: %Schema{type: :string}},
      source: StoredChangeSource,
      base_version: %Schema{type: :integer, minimum: 0},
      archive: %Schema{type: :boolean, default: false},
      artifacts: %Schema{type: :array, items: StoredChangeArtifact, maxItems: 200}
    }
  })
end
