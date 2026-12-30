defmodule GoodFlowsWeb.Schemas.TestIdentity do
  @moduledoc """
  The OpenAPI properties that name a test and say where it is, shared by the
  responses that list tests.
  """

  alias OpenApiSpex.Schema

  @doc "`job`, `group`, `path`, `name`, `parameter_id`, `file` and `line`."
  @spec properties() :: %{atom() => Schema.t()}
  def properties do
    %{
      job: %Schema{type: :string},
      group: %Schema{type: :string},
      path: %Schema{type: :array, items: %Schema{type: :string}},
      name: %Schema{type: :string},
      parameter_id: %Schema{
        nullable: true,
        anyOf: [
          %Schema{type: :integer, nullable: true},
          %Schema{type: :string, nullable: true},
          %Schema{type: :boolean, nullable: true}
        ],
        description:
          "`meta.parameter_id` of the test, which tells the parameter sets of one test " <>
            "apart. Null when there is none."
      },
      file: %Schema{type: :string, nullable: true},
      line: %Schema{type: :integer, nullable: true}
    }
  end
end
