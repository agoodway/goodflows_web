defmodule GoodFlows.CodeReviewFixtures do
  @moduledoc "Builders and HTTP helpers for `code-review/1` documents."

  import GoodFlows.ChangeRequestFixtures
  import Phoenix.ConnTest

  @endpoint GoodFlowsWeb.Endpoint

  @doc "A valid review of `commit` with no findings, merged with `overrides`."
  def code_review(commit, overrides \\ %{}) do
    Map.merge(
      %{
        "format" => "code-review/1",
        "review_id" => Ecto.UUID.generate(),
        "commit" => commit,
        "dirty" => false,
        "reviewer" => %{"name" => "gs-review"},
        "outcome" => "ship",
        "findings" => [],
        "report" => "# Review\n\nNothing to fix.\n"
      },
      overrides
    )
  end

  @doc "A finding with only its required fields, merged with `overrides`."
  def finding(severity, overrides \\ %{}) do
    Map.merge(
      %{
        "severity" => severity,
        "confidence" => "confirmed",
        "title" => "A #{severity}",
        "description" => "What goes wrong."
      },
      overrides
    )
  end

  @doc "The code reviews path of change request `number`, plus `suffix`."
  def code_reviews_path(slug, number, suffix \\ ""),
    do: cr_path(slug, number, "/code-reviews" <> suffix)

  @doc "Posts `review` and returns its `data`."
  def code_review!(conn, slug, number, review, status \\ 201) do
    conn
    |> post_json(code_reviews_path(slug, number), review)
    |> json_response(status)
    |> Map.fetch!("data")
  end

  @doc "Lists the change request's reviews and returns their `data`."
  def code_reviews(conn, slug, number),
    do: conn |> get(code_reviews_path(slug, number)) |> json_response(200) |> Map.fetch!("data")

  @doc "Reads review `review_id` and returns its `data`."
  def read_code_review(conn, slug, number, review_id) do
    conn
    |> get(code_reviews_path(slug, number, "/" <> review_id))
    |> json_response(200)
    |> Map.fetch!("data")
  end
end
