# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Govbr.IdToken do
  @moduledoc false
  # The claims of a token that passes every check of govbr.R6. JOSE checks only the signature. It raises on a
  # malformed token or key, and its errors carry the claims, so none of them goes on (govbr.R8).

  alias BrasilInterface.Govbr.Check

  # The smallest modulus of 2048 bits.
  @min_modulus Integer.pow(2, 2047)

  @doc "The claims of the token, or :error."
  @spec claims(String.t(), map(), String.t(), map()) :: {:ok, map()} | :error
  def claims(token, key_set, issuer, request) do
    with {:ok, kid} <- kid_of(token),
         [jwk] <- keys_named(key_set, kid),
         {_meta, {:RSAPublicKey, modulus, exponent}}
         when modulus >= @min_modulus and exponent >= 3 <-
           JOSE.JWK.to_key(jwk),
         {true, %JOSE.JWT{fields: claims}, _jws} <-
           JOSE.JWT.verify_strict(jwk, ["RS256"], token),
         true <- claims_ok?(claims, issuer, request) do
      {:ok, claims}
    else
      _failed -> :error
    end
  rescue
    _error -> :error
  end

  # The key the token names. JOSE ignores `crit`, which lists what a reader must understand (RFC 7515, 4.1.11):
  # this one understands no extension.
  defp kid_of(token) do
    header =
      token
      |> JOSE.JWS.peek_protected()
      |> JOSE.decode()

    case header do
      %{"crit" => _names} -> :error
      %{"kid" => kid} when is_binary(kid) -> {:ok, kid}
      _other -> :error
    end
  end

  # The RSA signature keys with this `kid`. Only the public part is read.
  defp keys_named(%{"keys" => keys}, kid) do
    for %{"kid" => ^kid, "kty" => "RSA"} = key <- keys,
        Map.get(key, "use", "sig") == "sig",
        Map.get(key, "alg", "RS256") == "RS256" do
      key
      |> Map.take(["kty", "n", "e"])
      |> JOSE.JWK.from_map()
    end
  end

  defp keys_named(_key_set, _kid), do: []

  defp claims_ok?(claims, issuer, %{client_id: client_id, expected_nonce: nonce}) do
    now = System.os_time(:second)

    claims["iss"] == issuer and
      client_id in List.wrap(claims["aud"]) and
      Map.get(claims, "azp", client_id) == client_id and
      claims["nonce"] == nonce and
      is_number(claims["exp"]) and claims["exp"] > now and
      started?(claims, now) and
      not Check.blank?(claims["sub"])
  end

  defp started?(%{"nbf" => nbf}, now), do: is_number(nbf) and nbf <= now
  defp started?(_claims, _now), do: true
end
