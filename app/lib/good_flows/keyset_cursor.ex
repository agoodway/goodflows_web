defmodule GoodFlows.KeysetCursor do
  @moduledoc """
  Changeset step for keyset pagination.

  Replaces a string `cursor` change with the caller's decoded position.
  Spry run lists and workflow-run lists each keep their own cursor grammar.
  Lists keyed on one positive integer (review policy versions, change
  request numbers) share `encode_integer/1` and `decode_integer/1`. Lists
  keyed on a timestamp and a UUID, newest first (defects, releases,
  deployments), share `encode_time_id/2`, `decode_time_id/1` and
  `before/3`.
  """
  import Ecto.Query

  @doc """
  Replaces a string `cursor` change with `decode.(cursor)`.

  A missing cursor is left alone. `:error` from `decode` is `message`
  (default `is invalid`) on `cursor`.
  """
  @spec put_cursor(Ecto.Changeset.t(), (String.t() -> {:ok, term()} | :error), String.t()) ::
          Ecto.Changeset.t()
  def put_cursor(changeset, decode, message \\ "is invalid") when is_function(decode, 1) do
    case Ecto.Changeset.get_change(changeset, :cursor) do
      nil -> changeset
      cursor -> store_cursor(changeset, decode.(cursor), message)
    end
  end

  defp store_cursor(changeset, {:ok, decoded}, _message),
    do: Ecto.Changeset.put_change(changeset, :cursor, decoded)

  defp store_cursor(changeset, :error, message),
    do: Ecto.Changeset.add_error(changeset, :cursor, message)

  @doc """
  Casts `"limit"` (1 to `max`, default `default`) and an `encode_integer/1`
  `"cursor"` from list params, as `{:ok, %{limit: _, cursor: _}}` or a
  changeset error.
  """
  @spec integer_page_params(map(), pos_integer(), pos_integer()) ::
          {:ok, %{limit: pos_integer(), cursor: pos_integer() | nil}}
          | {:error, Ecto.Changeset.t()}
  def integer_page_params(params, default, max) do
    {%{limit: default, cursor: nil}, %{limit: :integer, cursor: :string}}
    |> Ecto.Changeset.cast(params, [:limit, :cursor], empty_values: [])
    |> Ecto.Changeset.validate_number(:limit,
      greater_than_or_equal_to: 1,
      less_than_or_equal_to: max
    )
    |> put_cursor(&decode_integer/1)
    |> Ecto.Changeset.apply_action(:list)
  end

  @doc "Encodes a positive integer keyset position as an opaque cursor."
  @spec encode_integer(pos_integer()) :: String.t()
  def encode_integer(position), do: Base.url_encode64("v1:#{position}", padding: false)

  @doc "Decodes a cursor from `encode_integer/1`."
  @spec decode_integer(String.t()) :: {:ok, pos_integer()} | :error
  def decode_integer(cursor) do
    with {:ok, "v1:" <> digits} <- Base.url_decode64(cursor, padding: false),
         true <- Regex.match?(~r/\A[1-9][0-9]{0,15}\z/, digits) do
      {:ok, String.to_integer(digits)}
    else
      _other -> :error
    end
  end

  @doc "Encodes a timestamp and UUID keyset position as an opaque cursor."
  @spec encode_time_id(DateTime.t(), Ecto.UUID.t()) :: String.t()
  def encode_time_id(%DateTime{} = time, id),
    do: Base.url_encode64("v1:#{DateTime.to_iso8601(time)}|#{id}", padding: false)

  @doc "Decodes a cursor from `encode_time_id/2`."
  @spec decode_time_id(String.t()) :: {:ok, {DateTime.t(), Ecto.UUID.t()}} | :error
  def decode_time_id(cursor) do
    with {:ok, "v1:" <> rest} <- Base.url_decode64(cursor, padding: false),
         [time, id] <- String.split(rest, "|"),
         {:ok, time, 0} <- DateTime.from_iso8601(time),
         {:ok, id} <- Ecto.UUID.cast(id) do
      {:ok, {time, id}}
    else
      _other -> :error
    end
  end

  @doc """
  Keeps the rows after a `decode_time_id/1` position in a list ordered by
  `field` then `id`, both descending. A nil position keeps every row.
  """
  @spec before(Ecto.Queryable.t(), atom(), {DateTime.t(), Ecto.UUID.t()} | nil) ::
          Ecto.Query.t()
  def before(query, _field, nil), do: from(query)

  def before(query, field, {time, id}) do
    where(
      query,
      [r],
      field(r, ^field) < ^time or (field(r, ^field) == ^time and r.id < ^id)
    )
  end
end
