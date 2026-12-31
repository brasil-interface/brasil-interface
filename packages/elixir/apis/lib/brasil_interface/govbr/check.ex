# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Govbr.Check do
  @moduledoc false
  # The argument checks of the gov.br login, before any request (govbr.R1 to R4).

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Text

  @issuers ["https://sso.acesso.gov.br/", "https://sso.staging.acesso.gov.br/"]

  @doc "The issuer with its final slash, when every argument of `authorization_url/1` is good."
  @spec authorization(String.t(), map(), term(), term()) ::
          {:ok, String.t()} | {:error, Error.t()}
  def authorization(fun, request, issuer, scope) do
    with {:ok, issuer} <- issuer_of(fun, issuer),
         :ok <-
           require_texts(fun, "govbr.R2", [
             {"clientId", request.client_id},
             {"redirectUri", request.redirect_uri},
             {"state", request.state},
             {"nonce", request.nonce},
             {"scope", scope}
           ]),
         :ok <- require_openid(fun, scope),
         :ok <- require_verifier(fun, request.code_verifier),
         do: {:ok, issuer}
  end

  @doc "The issuer with its final slash, when every argument of `exchange_code/2` is good."
  @spec exchange(String.t(), map(), term()) :: {:ok, String.t()} | {:error, Error.t()}
  def exchange(fun, request, issuer) do
    with {:ok, issuer} <- issuer_of(fun, issuer),
         :ok <-
           require_texts(fun, "govbr.R4", [
             {"clientId", request.client_id},
             {"clientSecret", request.client_secret},
             {"redirectUri", request.redirect_uri},
             {"code", request.code},
             {"state", request.state},
             {"expectedState", request.expected_state},
             {"expectedNonce", request.expected_nonce}
           ]),
         :ok <- require_verifier(fun, request.code_verifier),
         do: {:ok, issuer}
  end

  # The issuer with its final slash (govbr.R1).
  defp issuer_of(fun, given) do
    issuer = if is_binary(given), do: String.replace_suffix(given, "/", "") <> "/", else: ""

    if issuer in @issuers or local?(issuer),
      do: {:ok, issuer},
      else: bad(fun, "issuer", "govbr.R1", "must be a gov.br issuer or http://127.0.0.1:<port>/")
  end

  defp local?(issuer) do
    case Regex.run(~r|\Ahttp://127\.0\.0\.1:([1-9][0-9]{0,4})/\z|, issuer) do
      [_all, port] -> String.to_integer(port) <= 65_535
      nil -> false
    end
  end

  defp require_texts(fun, rule, values) do
    case Enum.find(values, fn {_field, value} -> blank?(value) end) do
      nil -> :ok
      {field, _value} -> bad(fun, field, rule, "must be text that is not blank")
    end
  end

  @doc "Whether a value is not text, or is only spaces."
  @spec blank?(term()) :: boolean()
  def blank?(value), do: Text.trim(value) == "" or not String.valid?(value)

  defp require_openid(fun, scope) do
    if "openid" in String.split(scope, " "),
      do: :ok,
      else: bad(fun, "scope", "govbr.R2", "must include openid")
  end

  defp require_verifier(fun, verifier) do
    if is_binary(verifier) and Regex.match?(~r/\A[A-Za-z0-9\-._~]{43,128}\z/, verifier),
      do: :ok,
      else: bad(fun, "codeVerifier", "govbr.R3", "must be 43 to 128 of A-Z a-z 0-9 - . _ ~")
  end

  defp bad(fun, field, rule, what),
    do: {:error, Error.bad_argument(fun, field, rule, "#{fun}: #{field} #{what}")}
end
