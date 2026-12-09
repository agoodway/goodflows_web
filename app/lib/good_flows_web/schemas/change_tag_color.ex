defmodule GoodFlowsWeb.Schemas.ChangeTagColor do
  @moduledoc "OpenAPI schema: the colors a tag may have."
  require OpenApiSpex

  alias GoodFlows.ChangeTags.Tag

  OpenApiSpex.schema(%{
    title: "ChangeTagColor",
    description: "A tag's color, one of a fixed palette. A new tag is `gray` unless one is sent.",
    type: :string,
    enum: Tag.colors()
  })
end
