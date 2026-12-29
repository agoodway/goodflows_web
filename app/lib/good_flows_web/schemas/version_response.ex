defmodule GoodFlowsWeb.Schemas.VersionResponse do
  @moduledoc "OpenAPI schema for `GET /api/v1/version`."
  require OpenApiSpex

  alias GoodFlowsWeb.{ApiVersion, MinimumCliVersion}
  alias OpenApiSpex.Schema

  @release ~S"^\d+\.\d+\.\d+$"

  OpenApiSpex.schema(%{
    title: "VersionResponse",
    description:
      "The server's version, the build it runs, and the goodflows CLI releases it supports. " <>
        "Ignore fields you do not recognize: later server versions may add some.",
    type: :object,
    required: [:data],
    properties: %{
      data: %Schema{
        type: :object,
        required: [:version, :commit, :built_at, :minimum_cli_version],
        properties: %{
          version: %Schema{
            type: :string,
            pattern: @release,
            description:
              "The server version, `MAJOR.MINOR.PATCH`; the same as this document's `info.version`"
          },
          commit: %Schema{
            type: :string,
            pattern: "^[0-9a-f]{40}$",
            nullable: true,
            description: "The Git commit the server was built from, or null when it is not known"
          },
          built_at: %Schema{
            type: :string,
            format: :"date-time",
            nullable: true,
            description: "When the server was built, in UTC, or null when it is not known"
          },
          minimum_cli_version: %Schema{
            type: :string,
            pattern: @release,
            description:
              "The oldest supported goodflows CLI release, `MAJOR.MINOR.PATCH`; " <>
                "that release and every newer one are supported"
          }
        }
      }
    },
    example: %{
      "data" => %{
        "version" => ApiVersion.current(),
        "commit" => "71e3f4c2f13028bd22299e524d8179dd7a16ed6c",
        "built_at" => "2026-12-27T15:00:00Z",
        "minimum_cli_version" => MinimumCliVersion.current()
      }
    }
  })
end
