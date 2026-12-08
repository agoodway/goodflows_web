defmodule GoodFlowsWeb.Schemas.StoredChangeConflictResponse do
  @moduledoc "OpenAPI schema: a `409` a stored change create, push, commit or move is refused with."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.{
    StoredChangeArtifact,
    StoredChangeFile,
    StoredChangeState,
    StoredChangeValidation
  }

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangeConflictResponse",
    description: """
    `error` says why nothing was stored or moved:

    - `version_conflict`: the push's `base_version`, or the move's `version`, is not the
      latest version. `latest_version` is its number (0 for a change with no version); a push
      also gets its `files` and `artifacts` to merge against.
    - `change_locked`: the change's `state` (`in_progress`, `in_review`, `done` or
      `abandoned`) takes no ordinary push.
    - `archive_not_allowed`: an archive push outside `in_progress` and `in_review`; `state`
      names the change's state.
    - `change_archived`: the change has an archived version and takes no further pushes.
    - `change_exists`: the id is taken, by the change with `state` and `title`.
    - `transition_not_allowed`: no one moves a change `from` that state `to` that one.
    - `change_invalid`: a gated move (`backlog` to `ready_for_human`, the approving move) or
      an archive push found the latest version, validated again against the current specs
      snapshot, invalid; `validation` is the full result. Nothing else changed.
    """,
    type: :object,
    required: [:errors],
    properties: %{
      errors: %Schema{
        type: :object,
        required: [:error, :detail],
        properties: %{
          error: %Schema{
            type: :string,
            enum: ~w(version_conflict change_locked archive_not_allowed change_archived
                     change_exists transition_not_allowed change_invalid)
          },
          detail: %Schema{type: :string},
          latest_version: %Schema{type: :integer, minimum: 0},
          files: %Schema{type: :array, items: StoredChangeFile},
          artifacts: %Schema{type: :array, items: StoredChangeArtifact},
          state: StoredChangeState,
          title: %Schema{type: :string},
          from: StoredChangeState,
          to: StoredChangeState,
          validation: StoredChangeValidation
        }
      }
    },
    example: %{
      "errors" => %{
        "error" => "change_archived",
        "detail" =>
          "add-login is archived and takes no further pushes; give a new change a new id"
      }
    }
  })
end
