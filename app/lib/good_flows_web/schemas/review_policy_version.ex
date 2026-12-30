defmodule GoodFlowsWeb.Schemas.ReviewPolicyVersion do
  @moduledoc "OpenAPI schema for one review policy version."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.ReviewPolicyDocument
  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ReviewPolicyVersion",
    description:
      "Public keys see `note` and `written_by` as null, and `policy` and `effective` " <>
        "without `orchestrator.user_id`.",
    type: :object,
    required: [
      :version,
      :previous_version,
      :policy,
      :effective,
      :note,
      :written_by,
      :inserted_at,
      :active_settings,
      :builtin_ignore_paths
    ],
    properties: %{
      version: %Schema{type: :integer, minimum: 0},
      previous_version: %Schema{type: :integer, minimum: 0, nullable: true},
      policy: ReviewPolicyDocument,
      effective: ReviewPolicyDocument,
      note: %Schema{type: :string, nullable: true},
      written_by: %Schema{
        type: :object,
        nullable: true,
        properties: %{user_id: %Schema{type: :string, format: :uuid, nullable: true}}
      },
      inserted_at: %Schema{type: :string, format: :"date-time", nullable: true},
      active_settings: %Schema{
        type: :array,
        items: %Schema{type: :string},
        description: "Dotted settings that take effect in this server version"
      },
      builtin_ignore_paths: %Schema{
        type: :array,
        items: %Schema{type: :string},
        description:
          "Globs the server always leaves out of evidence and coverage, on top of " <>
            "`effective.evidence.ignore_paths`. A policy cannot remove them, and they are " <>
            "not part of `policy` or `effective`. Like `evidence.ignore_paths`, they also " <>
            "decide whether review answers carry across commits that touch only them"
      },
      builtin_paths: %Schema{
        type: :array,
        items: %Schema{
          type: :object,
          required: [:glob, :outcome],
          properties: %{
            glob: %Schema{type: :string},
            outcome: %Schema{type: :string, enum: ["needs_review", "blocked", "ignore"]}
          }
        },
        description:
          "Sensitive path entries the server applies after `effective.paths` for every " <>
            "project: the root `goodflows.toml` needs review. An `effective.paths` entry " <>
            "with exactly the same glob replaces a built-in entry, whatever its outcome; " <>
            "other globs add to it. They are not part of `policy` or `effective` and do " <>
            "not count toward the limit of 100 `paths` entries. Optional: a server " <>
            "without built-in sensitive paths leaves it out, and clients treat a missing " <>
            "field as no built-in entries"
      }
    }
  })
end
