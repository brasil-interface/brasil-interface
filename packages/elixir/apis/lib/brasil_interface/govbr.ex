# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Govbr do
  @moduledoc """
  gov.br Login Único (`govbr.R1` to `R8`), for public bodies only: a production credential needs an
  official government domain.

  The `issuer` of a request is `production_issuer/0` (the default), `staging_issuer/0`, or
  `http://127.0.0.1:<port>/` for the fake server.
  """

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Govbr.AuthorizationRequest
  alias BrasilInterface.Govbr.Check
  alias BrasilInterface.Govbr.Exchange
  alias BrasilInterface.Govbr.ExchangeRequest
  alias BrasilInterface.Govbr.IdToken
  alias BrasilInterface.Govbr.Session

  @production "https://sso.acesso.gov.br/"
  @staging "https://sso.staging.acesso.gov.br/"
  @scope "openid email profile govbr_confiabilidades govbr_confiabilidades_idtoken"

  @doc "The issuer of real logins, the default (`govbr.R1`)."
  @spec production_issuer() :: String.t()
  def production_issuer, do: @production

  @doc "The issuer of the gov.br test environment (`govbr.R1`)."
  @spec staging_issuer() :: String.t()
  def staging_issuer, do: @staging

  @doc "The scope of a request that names none (`govbr.R2`)."
  @spec default_scope() :: String.t()
  def default_scope, do: @scope

  @doc "The address of the gov.br login page, with PKCE (`govbr.R2`, `R3`)."
  @spec authorization_url(AuthorizationRequest.t()) :: {:ok, String.t()} | {:error, Error.t()}
  def authorization_url(%AuthorizationRequest{} = request) do
    fun = "govbr.authorizationUrl"
    scope = request.scope || @scope

    with {:ok, issuer} <- Check.authorization(fun, request, issuer_of(request), scope) do
      digest = :crypto.hash(:sha256, request.code_verifier)

      query =
        URI.encode_query(
          response_type: "code",
          client_id: request.client_id,
          scope: scope,
          redirect_uri: request.redirect_uri,
          nonce: request.nonce,
          state: request.state,
          code_challenge: Base.url_encode64(digest, padding: false),
          code_challenge_method: "S256"
        )

      {:ok, "#{issuer}authorize?#{query}"}
    end
  end

  def authorization_url(_other),
    do: bad("govbr.authorizationUrl", "request", "govbr.R2", "must be an AuthorizationRequest")

  @doc """
  Trades the code for the ID token (`govbr.R5`), checks the token (`govbr.R6`) and returns who logged in.
  The options are `timeout` and `user_agent`.
  """
  @spec exchange_code(ExchangeRequest.t(), [{:timeout, number()} | {:user_agent, String.t()}]) ::
          {:ok, Session.t()} | {:error, Error.t()}
  def exchange_code(request, opts \\ [])

  def exchange_code(%ExchangeRequest{} = request, opts) do
    fun = "govbr.exchangeCode"

    with {:ok, issuer} <- Check.exchange(fun, request, issuer_of(request)),
         {:ok, token, key_set} <- Exchange.fetch(fun, issuer, request, opts) do
      case IdToken.claims(token, key_set, issuer, request) do
        {:ok, claims} -> {:ok, Session.read(claims, issuer)}
        :error -> {:error, Error.new(:upstream, fun, "#{fun}: the id_token is bad", "govbr.R6")}
      end
    end
  end

  def exchange_code(_other, _opts),
    do: bad("govbr.exchangeCode", "request", "govbr.R4", "must be an ExchangeRequest")

  defp issuer_of(request), do: request.issuer || @production

  defp bad(fun, field, rule, what),
    do: {:error, Error.bad_argument(fun, field, rule, "#{fun}: #{field} #{what}")}
end
