defmodule GoodFlows.Oauth.RateLimit do
  @moduledoc """
  Database-backed fixed-window rate limits keyed by HMAC of client IP.
  """

  import Ecto.Query

  alias GoodFlows.Repo
  alias GoodFlowsWeb.ClientIP

  @global_bucket "dcr:global"

  @doc "Take one unit from the global and per-IP DCR windows."
  @spec hit_dcr(Plug.Conn.t()) :: :ok | {:error, :rate_limited}
  def hit_dcr(%Plug.Conn{} = conn) do
    now = DateTime.utc_now(:second)
    window = window_started_at(now)
    ip_bucket = ip_bucket(conn)

    with :ok <- hit(ip_bucket, window, ip_limit()),
         :ok <- hit(@global_bucket, window, global_limit()) do
      :ok
    end
  end

  @doc "Delete rate-limit rows older than two windows."
  @spec prune(DateTime.t()) :: non_neg_integer()
  def prune(now \\ DateTime.utc_now(:second)) do
    cutoff = DateTime.add(window_started_at(now), -2 * window_seconds(), :second)

    {count, _} =
      Repo.delete_all(from r in "oauth_rate_limits", where: r.window_started_at < ^cutoff)

    count
  end

  defp hit(bucket, window, limit) do
    %{rows: [[current]]} =
      Repo.query!(
        """
        INSERT INTO oauth_rate_limits (id, bucket, window_started_at, count, inserted_at, updated_at)
        VALUES ($1, $2, $3, 1, NOW(), NOW())
        ON CONFLICT (bucket, window_started_at)
        DO UPDATE SET count = oauth_rate_limits.count + 1, updated_at = NOW()
        RETURNING count
        """,
        [Ecto.UUID.bingenerate(), bucket, window]
      )

    if current > limit, do: {:error, :rate_limited}, else: :ok
  end

  defp ip_bucket(conn) do
    ip = conn.assigns[:client_ip] || ClientIP.resolve(conn)
    ip = ClientIP.to_string(ip)
    digest = :crypto.mac(:hmac, :sha256, pepper(), ip)
    "dcr:ip:" <> Base.encode16(digest, case: :lower)
  end

  defp window_started_at(now) do
    seconds = window_seconds()
    unix = div(DateTime.to_unix(now), seconds) * seconds
    DateTime.from_unix!(unix)
  end

  defp pepper do
    :good_flows
    |> Application.fetch_env!(:oauth)
    |> Keyword.get(:rate_limit_pepper)
    |> Kernel.||(Application.fetch_env!(:good_flows, GoodFlowsWeb.Endpoint)[:secret_key_base])
  end

  defp window_seconds do
    :good_flows |> Application.fetch_env!(:oauth) |> Keyword.get(:dcr_window_seconds, 3_600)
  end

  defp ip_limit do
    :good_flows |> Application.fetch_env!(:oauth) |> Keyword.get(:dcr_ip_limit, 10)
  end

  defp global_limit do
    :good_flows |> Application.fetch_env!(:oauth) |> Keyword.get(:dcr_global_limit, 100)
  end
end
