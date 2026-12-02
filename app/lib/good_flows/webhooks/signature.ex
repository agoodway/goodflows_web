defmodule GoodFlows.Webhooks.Signature do
  @moduledoc """
  Standard Webhooks symmetric (`v1`) signing of webhook deliveries.

  A signing secret is `whsec_` followed by the base64 of 32 bytes from
  `:crypto.strong_rand_bytes/1`. `headers/4` returns `webhook-id`,
  `webhook-timestamp` and `webhook-signature`: a space-separated list of
  `v1,<base64 HMAC-SHA256>`, one per secret, each over
  `<webhook-id>.<webhook-timestamp>.<body>` keyed with the decoded secret.
  """

  @secret_bytes 32

  @doc "A new signing secret."
  @spec generate_secret() :: String.t()
  def generate_secret,
    do: "whsec_" <> Base.encode64(:crypto.strong_rand_bytes(@secret_bytes))

  @doc """
  The Standard Webhooks headers for one attempt of `body` with message id
  `id`, signed at `timestamp` (Unix seconds) with each of `secrets`, in
  order.
  """
  @spec headers([String.t(), ...], String.t(), integer(), iodata()) :: [{String.t(), String.t()}]
  def headers([_ | _] = secrets, id, timestamp, body) do
    content = [id, ".", Integer.to_string(timestamp), ".", body]

    signatures =
      Enum.map_join(secrets, " ", fn "whsec_" <> encoded ->
        "v1," <> Base.encode64(:crypto.mac(:hmac, :sha256, Base.decode64!(encoded), content))
      end)

    [
      {"webhook-id", id},
      {"webhook-timestamp", Integer.to_string(timestamp)},
      {"webhook-signature", signatures}
    ]
  end
end
