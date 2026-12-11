defmodule GoodFlowsWeb.Schemas.ProjectUpdateRequest do
  @moduledoc "Editable project settings shared by create, update and response schemas."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  @default_branch %Schema{
    type: :string,
    minLength: 1,
    description:
      "The fallback cache scope: 1 to 256 UTF-8 bytes with no control characters. " <>
        "Not validated as a Git branch name.",
    example: "main"
  }

  @url %Schema{
    type: :string,
    format: :uri,
    nullable: true,
    minLength: 1,
    maxLength: 2048,
    description:
      "HTTPS URL of at most 2,048 bytes with a host and no userinfo, whitespace or control characters."
  }

  @text_fields (for {field, limit} <- [name: 120, description: 300, install_command: 512],
                    into: %{} do
                  {field,
                   %Schema{
                     type: :string,
                     nullable: true,
                     minLength: 1,
                     maxLength: limit,
                     description:
                       "1 to #{limit} UTF-8 bytes. No blank values, newlines or control characters."
                   }}
                end)

  OpenApiSpex.schema(%{
    title: "ProjectUpdateRequest",
    description: """
    Send any subset of settings. An empty object changes nothing. Send `null` to clear
    optional metadata. Empty strings, unknown keys and `slug` return `422`.
    """,
    type: :object,
    additionalProperties: false,
    properties:
      Map.merge(@text_fields, %{
        default_branch: @default_branch,
        visibility: %Schema{type: :string, enum: ["private", "public"]},
        homepage_url: @url,
        repository_url: @url
      }),
    example: %{"visibility" => "public", "name" => "Goodcases", "homepage_url" => nil}
  })
end
