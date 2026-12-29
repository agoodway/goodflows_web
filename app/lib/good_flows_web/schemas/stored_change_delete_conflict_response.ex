defmodule GoodFlowsWeb.Schemas.StoredChangeDeleteConflictResponse do
  @moduledoc "OpenAPI schema: the `409` of a stored change delete, either refusal."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.{StoredChangeArchivedDeleteResponse, StoredChangeLinkedResponse}

  OpenApiSpex.schema(%{
    title: "StoredChangeDeleteConflictResponse",
    description:
      "While any change request links the change, the linked body " <>
        "(`StoredChangeLinkedResponse`, with no `error`); otherwise, while the change has a " <>
        "version marked archived, `change_archived` (`StoredChangeArchivedDeleteResponse`).",
    oneOf: [StoredChangeLinkedResponse, StoredChangeArchivedDeleteResponse]
  })
end
