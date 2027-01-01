# frozen_string_literal: true

require "digest"
require "jwt"

module BrasilInterface
  # gov.br Login Único (govbr.R1 to R8), for public bodies only: a production credential needs an official government
  # domain.
  module Govbr
    PRODUCTION_ISSUER = "https://sso.acesso.gov.br/"
    STAGING_ISSUER = "https://sso.staging.acesso.gov.br/"
    DEFAULT_SCOPE = "openid email profile govbr_confiabilidades govbr_confiabilidades_idtoken"

    # Who logged in (govbr.R7). `sub` is the CPF, as gov.br sent it, `expires_at` the seconds since 1970 when the ID
    # token ends, and `level` the account level, e.g. "gold". An optional value that gov.br did not send is nil.
    Session = Data.define(:sub, :issuer, :expires_at, :name, :email, :email_verified, :amr, :level)

    LOCAL_ISSUER = %r{\Ahttp://127\.0\.0\.1:([1-9][0-9]{0,4})/\z}
    VERIFIER = /\A[A-Za-z0-9\-._~]{43,128}\z/
    MIN_KEY_BITS = 2048
    # Every option is written out: JWT.decode takes the ones not given from a global configuration, and skips a check
    # whose option is misspelled. known_crit makes it refuse a header extension it does not know.
    CHECKS = {
      algorithms: ["RS256"], leeway: 0, exp_leeway: 0, nbf_leeway: 0, required_claims: ["exp"], verify_expiration: true,
      verify_not_before: true, verify_iss: true, verify_aud: true, verify_iat: false, verify_jti: false,
      verify_sub: false, known_crit: ["b64"], strict_base64url: true
    }.freeze

    module_function

    # The address of the gov.br login page, with PKCE (govbr.R2, govbr.R3). `state`, `nonce` and `code_verifier` are new
    # and random for each login: keep them in the user's session. `issuer` is PRODUCTION_ISSUER, STAGING_ISSUER, or
    # `http://127.0.0.1:<port>/` for the fake server.
    def authorization_url(client_id:, redirect_uri:, state:, nonce:, code_verifier:, scope: DEFAULT_SCOPE, issuer: PRODUCTION_ISSUER)
      fn = "govbr.authorizationUrl"
      scope = DEFAULT_SCOPE if scope.nil?
      root = issuer_of(fn, issuer)
      require_text(fn, "govbr.R2", "clientId" => client_id, "redirectUri" => redirect_uri, "state" => state, "nonce" => nonce, "scope" => scope)
      raise ApiError.bad_argument(fn, "scope", "govbr.R2", "scope must include openid") unless scope.split(/ /).include?("openid")

      require_verifier(fn, code_verifier)
      query = URI.encode_www_form(
        response_type: "code", client_id:, scope:, redirect_uri:, nonce:, state:,
        code_challenge: [Digest::SHA256.digest(code_verifier)].pack("m0").tr("+/", "-_").delete("="),
        code_challenge_method: "S256"
      )
      "#{root}authorize?#{query}"
    end

    # Trades the code for the ID token (govbr.R5), checks the token (govbr.R6) and returns who logged in. `code` and
    # `state` came back to `redirect_uri`; `expected_state`, `expected_nonce` and `code_verifier` are the ones kept in the
    # user's session.
    def exchange_code(client_id:, client_secret:, redirect_uri:, code:, state:, expected_state:, expected_nonce:, code_verifier:,
      issuer: PRODUCTION_ISSUER, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "govbr.exchangeCode"
      root = issuer_of(fn, issuer)
      require_text(fn, "govbr.R4", "clientId" => client_id, "clientSecret" => client_secret, "redirectUri" => redirect_uri,
        "code" => code, "state" => state, "expectedState" => expected_state, "expectedNonce" => expected_nonce)
      require_verifier(fn, code_verifier)
      client = Apis::Http.client(fn, root, timeout:, user_agent:)
      raise bad_input(fn, "state", "govbr.R4", "state is not the one of this session") if state != expected_state

      form = {grant_type: "authorization_code", code:, redirect_uri:, code_verifier:}
      token = token_of(client, form, ["#{client_id.b}:#{client_secret.b}"].pack("m0"))
      claims = verified(token, object_of(fn, ask(client, "/jwk")), root, client_id)
      raise rejected(fn, "govbr.R6", "the id_token did not pass the checks") unless claims && ours?(claims, client_id, expected_nonce)

      session_of(claims, root)
    end

    def rejected(fn, rule, what)
      ApiError.new(:upstream, fn, rule, "#{fn}: #{what}")
    end

    def bad_input(fn, field, rule, what)
      ApiError.new(:invalid_input, fn, rule, "#{fn}: #{what}", field:)
    end

    def require_text(fn, rule, values)
      values.each do |field, value|
        raise ApiError.bad_argument(fn, field, rule, "#{field} must be text that is not blank") if Apis::Text.trimmed(value).empty?
      end
    end

    def require_verifier(fn, verifier)
      return if VERIFIER.match?(Apis::Http.text(verifier).to_s)

      raise ApiError.bad_argument(fn, "codeVerifier", "govbr.R3", "codeVerifier must be 43 to 128 of A-Z a-z 0-9 - . _ ~")
    end

    # The issuer with its final slash (govbr.R1).
    def issuer_of(fn, given)
      given = PRODUCTION_ISSUER if given.nil?
      issuer = "#{Apis::Http.text(given).to_s.delete_suffix("/")}/"
      return issuer if [PRODUCTION_ISSUER, STAGING_ISSUER].include?(issuer) || issuer[LOCAL_ISSUER, 1].to_i.between?(1, 65_535)

      raise ApiError.bad_argument(fn, "issuer", "govbr.R1", "issuer must be a gov.br issuer or http://127.0.0.1:<port>/")
    end

    # One request, never sent again: a code works once (govbr.R5).
    def ask(client, path, body: nil, headers: {})
      Apis::Http.fetch(client, path, body:, headers:, max_body: Apis::Http::MEBIBYTE, secret: true)
    rescue ApiError => e
      # A new error: the cause of the first can hold part of the reply (govbr.R8), and Ruby does not take it off.
      raise ApiError.new(e.kind, e.function, e.rule, e.message, retry_after: e.retry_after), cause: nil
    end

    # The ID token that the code gives (govbr.R5).
    def token_of(client, form, basic)
      fn = client.fn
      headers = {"authorization" => "Basic #{basic}", "content-type" => "application/x-www-form-urlencoded"}
      reply = ask(client, "/token", body: URI.encode_www_form(form), headers:)
      raise bad_input(fn, "code", "govbr.R5", "gov.br refused the code") if reply.status == 400
      raise ApiError.new(:auth, fn, "govbr.R5", "#{fn}: HTTP #{reply.status}") if [401, 403].include?(reply.status)

      token = object_of(fn, reply)["id_token"]
      raise rejected(fn, "govbr.R5", "the reply has no id_token") unless token.is_a?(String)

      token
    end

    # The JSON object of a 200 reply, else upstream (govbr.R5).
    def object_of(fn, reply)
      raise rejected(fn, "govbr.R5", "HTTP #{reply.status}") unless reply.status == 200

      body = Apis::Http.json_of(reply.text)
      raise rejected(fn, "govbr.R5", "the reply is not a JSON object") unless body.is_a?(Hash)

      body
    end

    # The claims when jwt accepts the token with the key it names, else nil (govbr.R6). Nil and not an error: the errors
    # of jwt carry claims, and would stay as the cause (govbr.R8).
    def verified(token, key_set, issuer, client_id)
      header = JWT::EncodedToken.new(token, strict_base64url: true).header
      key = key_of(key_set["keys"], header["kid"])
      # jwt takes "rs256" and an exponent of 1 too, and only warns about a short key.
      return nil unless header["alg"] == "RS256" && key && key.n.num_bits >= MIN_KEY_BITS && key.e.to_i >= 3

      JWT.decode(token, key, true, {**CHECKS, iss: issuer, aud: client_id}).first
    rescue
      nil
    end

    # The one public RSA key for RS256 signatures with this name, or nil.
    def key_of(keys, kid)
      found = keys.select do |key|
        key.is_a?(Hash) && key["kid"] == kid && key["kty"] == "RSA" && !key.key?("d") &&
          key.fetch("use", "sig") == "sig" && key.fetch("alg", "RS256") == "RS256"
      end
      JWT::JWK.new(found.first).verify_key if kid.is_a?(String) && found.one?
    end

    # The checks of govbr.R6 that jwt does not make.
    def ours?(claims, client_id, nonce)
      !Apis::Text.trimmed(claims["sub"]).empty? && claims["nonce"] == nonce && claims.fetch("azp", client_id) == client_id
    end

    def text_or_nil(value)
      value if value.is_a?(String)
    end

    # The session of claims that passed every check (govbr.R7).
    def session_of(claims, issuer)
      amr = claims["amr"]
      info = claims["reliability_info"]
      Session.new(
        sub: claims["sub"],
        issuer:,
        expires_at: claims["exp"],
        name: text_or_nil(claims["name"]),
        email: text_or_nil(claims["email"]),
        # The guide shows the text "true" where OpenID Connect has a boolean.
        email_verified: {true => true, "true" => true, false => false, "false" => false}[claims["email_verified"]],
        amr: (amr if amr.is_a?(Array) && amr.all?(String)),
        level: (text_or_nil(info["level"]) if info.is_a?(Hash))
      )
    end

    private_class_method :rejected, :bad_input, :require_text, :require_verifier, :issuer_of, :ask, :token_of, :object_of,
      :verified, :key_of, :ours?, :text_or_nil, :session_of
    private_constant :LOCAL_ISSUER, :VERIFIER, :MIN_KEY_BITS, :CHECKS
  end
end
