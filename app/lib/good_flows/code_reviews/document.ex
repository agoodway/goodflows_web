defmodule GoodFlows.CodeReviews.Document do
  @moduledoc """
  Validates a normalized `code-review/1` document.

  Errors are keyed by path, such as `findings[3].severity`; an unknown key
  is an error on the object that holds it. Messages say what to send and
  never repeat a submitted key or value.
  """

  alias GoodFlows.DocumentErrors
  alias GoodFlows.TestReports.Shape

  @format "code-review/1"
  @outcomes ~w(ship fix_first dont_ship)
  @severities ~w(blocker should_fix note)
  @confidences ~w(confirmed plausible)
  @max_findings 200
  @max_report_bytes 1_048_576
  @max_reviewer_bytes 128
  @max_title_bytes 300
  @max_path_bytes 4_096

  @uuid ~r/\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/
  @commit ~r/\A(?:[0-9a-f]{40}|[0-9a-f]{64})\z/
  @control ~r/[\x{0000}-\x{001F}\x{007F}-\x{009F}]/u

  @rules %{
    "format" => "must be #{@format}",
    "review_id" => "must be a UUID in lowercase hex with hyphens, made new for each review",
    "commit" => "must be the full commit id, 40 or 64 lowercase hex characters",
    "dirty" => "must be true when the reviewed code had uncommitted changes, else false",
    "reviewer" => "must be an object with a name and, optionally, a model",
    "name" =>
      "must be text of 1 to #{@max_reviewer_bytes} bytes, not blank and without control characters",
    "model" =>
      "must be text of 1 to #{@max_reviewer_bytes} bytes, not blank and without control " <>
        "characters; leave it out when there is none",
    "outcome" => "must be ship, fix_first or dont_ship",
    "findings" => "must be a list of at most #{@max_findings} findings; send [] for none",
    "report" =>
      "must be Markdown of at most #{@max_report_bytes} UTF-8 bytes that is not blank; " <>
        "shorten a longer one",
    "severity" => "must be blocker, should_fix or note",
    "confidence" => "must be confirmed or plausible",
    "title" => "must be text of 1 to #{@max_title_bytes} bytes that is not blank",
    "description" => "must be text that is not blank",
    "path" =>
      "must be a relative path of 1 to #{@max_path_bytes} bytes without control characters; " <>
        "leave it out when there is none",
    "line" =>
      "must be a positive integer beside a path; add the path, or leave the line out when " <>
        "there is none",
    "suggested_fix" => "must be text that is not blank; leave it out when there is none"
  }

  @doc "The only accepted `format`."
  @spec format() :: String.t()
  def format, do: @format

  @doc "The outcomes a review can have."
  @spec outcomes() :: [String.t()]
  def outcomes, do: @outcomes

  @doc "The severities a finding can have, worst first."
  @spec severities() :: [String.t()]
  def severities, do: @severities

  @doc "The confidences a finding can have."
  @spec confidences() :: [String.t()]
  def confidences, do: @confidences

  @doc "How many findings a review holds at most."
  @spec max_findings() :: pos_integer()
  def max_findings, do: @max_findings

  @doc "Returns `:ok`, or the errors of a normalized body."
  @spec validate(term()) :: :ok | {:error, {:invalid_body, DocumentErrors.errors()}}
  def validate(body) do
    case Shape.check(body, spec(), []) do
      [] ->
        :ok

      errors ->
        {:error, {:invalid_body, errors |> Enum.map(&explain/1) |> DocumentErrors.render()}}
    end
  end

  defp spec, do: {:object, fields()}

  defp fields do
    %{
      "format" => {:enum, [@format]},
      "review_id" => {:string, format: @uuid},
      "commit" => {:string, format: @commit},
      "dirty" => :boolean,
      "reviewer" => {:object, reviewer_fields()},
      "outcome" => {:enum, @outcomes},
      "findings" => {:list, {:fun, &finding_errors/2, :finding}, max: @max_findings},
      "report" => {:string, max: @max_report_bytes, non_blank: true}
    }
  end

  defp reviewer_fields do
    label = {:string, min: 1, max: @max_reviewer_bytes, non_blank: true, no_control: true}
    %{"name" => label, "model" => {:omit, label}}
  end

  defp finding_fields do
    %{
      "severity" => {:enum, @severities},
      "confidence" => {:enum, @confidences},
      "title" => {:string, min: 1, max: @max_title_bytes, non_blank: true},
      "description" => {:string, non_blank: true},
      "path" => {:omit, {:fun, &path_errors/2, :path}},
      "line" => {:omit, {:int, 1}},
      "suggested_fix" => {:omit, {:string, non_blank: true}}
    }
  end

  defp finding_errors(finding, path) do
    errors = Shape.check_into(finding, {:object, finding_fields()}, path, [])

    if errors == [] and is_map_key(finding, "line") and not is_map_key(finding, "path"),
      do: [{["line" | path], "needs a path"}],
      else: errors
  end

  defp path_errors(value, path) do
    if is_binary(value) and byte_size(value) in 1..@max_path_bytes and
         not String.starts_with?(value, "/") and not Regex.match?(@control, value),
       do: [],
       else: [{path, "is invalid"}]
  end

  # The checker's messages, replaced by the rule of the key at fault.
  defp explain({path, "has an unknown field"}),
    do: {path, "has an unknown key; send only #{path |> keys_at() |> Enum.join(", ")}"}

  defp explain({[], _message}), do: {[], "must be a JSON object holding one #{@format} document"}

  defp explain({path, message}) do
    case {List.last(path), message} do
      {index, _message} when is_integer(index) ->
        {path, "must be an object with #{Enum.join(keys_at(path), ", ")}"}

      {key, "is required"} ->
        {path, "is required and " <> Map.fetch!(@rules, key)}

      {key, _message} ->
        {path, Map.fetch!(@rules, key)}
    end
  end

  defp keys_at([]), do: fields() |> Map.keys()
  defp keys_at(["reviewer"]), do: reviewer_fields() |> Map.keys()
  defp keys_at(["findings", _index]), do: finding_fields() |> Map.keys()
end
