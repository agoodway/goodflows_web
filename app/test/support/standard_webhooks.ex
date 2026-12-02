defmodule GoodFlows.StandardWebhooks do
  @moduledoc """
  A receiver-side verifier written from the Standard Webhooks
  specification (https://www.standardwebhooks.com, symmetric `v1`), not
  from the server's signing code, so tests check deliveries the way a
  receiver's library does.

  The signed content is `<webhook-id>.<webhook-timestamp>.<body>`, the key
  is the base64 part of a `whsec_` secret decoded, the signature is the
  base64 HMAC-SHA256 of the content, and `webhook-signature` is a
  space-delimited list of `v1,<signature>` entries; one match verifies.
  A timestamp more than 5 minutes from now is refused, as the
  specification's reference libraries do.
  """

  @tolerance_seconds 5 * 60

  @doc "Verifies a request's headers (lowercase names) and raw body with `secret`."
  @spec verify(map(), binary(), String.t()) :: :ok | {:error, atom()}
  def verify(headers, body, "whsec_" <> encoded) do
    with id when is_binary(id) <- headers["webhook-id"],
         ts when is_binary(ts) <- headers["webhook-timestamp"],
         sigs when is_binary(sigs) <- headers["webhook-signature"],
         {timestamp, ""} <- Integer.parse(ts),
         true <-
           abs(System.os_time(:second) - timestamp) <= @tolerance_seconds || :stale,
         {:ok, key} <- Base.decode64(encoded) do
      expected =
        :hmac |> :crypto.mac(:sha256, key, "#{id}.#{ts}.#{body}") |> Base.encode64()

      matched? =
        sigs
        |> String.split(" ")
        |> Enum.any?(fn
          "v1," <> signature -> Plug.Crypto.secure_compare(signature, expected)
          _other -> false
        end)

      if matched?, do: :ok, else: {:error, :no_matching_signature}
    else
      :stale -> {:error, :stale_timestamp}
      _missing -> {:error, :missing_or_malformed_headers}
    end
  end

  @doc "The `v1` entries of a `webhook-signature` header."
  @spec signatures(map()) :: [String.t()]
  def signatures(headers),
    do: headers |> Map.get("webhook-signature", "") |> String.split(" ", trim: true)
end
