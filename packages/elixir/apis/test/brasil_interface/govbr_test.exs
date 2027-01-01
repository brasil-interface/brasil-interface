# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.GovbrTest do
  # Every person, client, code and key here is invented, and the keys are new in each run.
  use ExUnit.Case, async: true

  import BrasilInterface.Apis.GovbrServer
  import BrasilInterface.Apis.WireServer, only: [response: 2]

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Govbr
  alias BrasilInterface.Govbr.AuthorizationRequest
  alias BrasilInterface.Govbr.ExchangeRequest
  alias BrasilInterface.Govbr.Session

  @verifier "invented-verifier-0123456789-0123456789-abcdef"
  @client "test-client.example"
  @id_claim "00000000191"
  @secrets ["invented-secret", "invented-code", @verifier, "state-1", "nonce-1", @id_claim, "eyJ"]

  setup_all do
    %{key: new_key(2048), other: new_key(2048), weak: new_key(1024)}
  end

  describe "authorization_url/1" do
    test "builds the production address, with the challenge and not the verifier" do
      {:ok, text} = authorize()
      %URI{query: query} = uri = URI.parse(text)

      assert "#{uri.scheme}://#{uri.host}#{uri.path}" == "https://sso.acesso.gov.br/authorize"

      assert URI.decode_query(query) == %{
               "response_type" => "code",
               "client_id" => @client,
               "scope" =>
                 "openid email profile govbr_confiabilidades govbr_confiabilidades_idtoken",
               "redirect_uri" => "https://app.example/back?a=1&b=2",
               "nonce" => "nonce-1",
               "state" => "state-1",
               "code_challenge" => b64(:crypto.hash(:sha256, @verifier)),
               "code_challenge_method" => "S256"
             }

      refute text =~ @verifier
      assert text == elem(authorize(scope: Govbr.default_scope()), 1)
    end

    test "computes the challenge of RFC 7636, appendix B" do
      request = authorization(code_verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
      {:ok, url} = Govbr.authorization_url(request)
      assert url =~ "code_challenge=E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM&"
    end

    test "takes the closed list of issuers, with or without the final slash" do
      for {given, root} <- [
            {Govbr.production_issuer(), "https://sso.acesso.gov.br/"},
            {Govbr.staging_issuer(), "https://sso.staging.acesso.gov.br/"},
            {"https://sso.staging.acesso.gov.br", "https://sso.staging.acesso.gov.br/"},
            {"http://127.0.0.1:8080", "http://127.0.0.1:8080/"}
          ] do
        {:ok, url} = authorize(issuer: given)
        assert String.starts_with?(url, root <> "authorize?")
      end
    end

    test "refuses any other issuer" do
      for given <- [
            "",
            1,
            "http://sso.acesso.gov.br/",
            "https://sso.acesso.gov.br//",
            "https://sso.acesso.gov.br/\n",
            "https://sso.acesso.gov.br.evil.example/",
            "https://user@sso.acesso.gov.br/",
            "http://localhost:8080/",
            "http://127.0.0.1/",
            "http://127.0.0.1:0/",
            "http://127.0.0.1:65536/",
            "http://127.0.0.1:8080@evil.example/",
            "http://127.0.0.1:8080/x/",
            "https://127.0.0.1:8080/"
          ] do
        result = authorize(issuer: given)
        assert {given, failure(result)} == {given, {:invalid_argument, "govbr.R1", "issuer"}}
      end
    end

    test "refuses a bad argument" do
      for {change, rule, field} <- [
            {[client_id: " "], "govbr.R2", "clientId"},
            {[redirect_uri: ""], "govbr.R2", "redirectUri"},
            {[state: ""], "govbr.R2", "state"},
            {[state: <<255>>], "govbr.R2", "state"},
            {[nonce: nil], "govbr.R2", "nonce"},
            {[scope: "email openid2"], "govbr.R2", "scope"},
            {[code_verifier: nil], "govbr.R3", "codeVerifier"},
            {[code_verifier: String.duplicate("a", 42)], "govbr.R3", "codeVerifier"},
            {[code_verifier: String.duplicate("a", 129)], "govbr.R3", "codeVerifier"},
            {[code_verifier: String.duplicate("a", 43) <> "+"], "govbr.R3", "codeVerifier"},
            {[code_verifier: String.duplicate("a", 43) <> "\n"], "govbr.R3", "codeVerifier"}
          ] do
        result = authorize(change)
        assert failure(result) == {:invalid_argument, rule, field}
      end

      assert failure(Govbr.authorization_url(%{state: "state-1"})) ==
               {:invalid_argument, "govbr.R2", "request"}
    end
  end

  test "the printed form of a request hides its secrets (govbr.R8)" do
    for request <- [authorization(), exchange_request("http://127.0.0.1:1/")] do
      shown = inspect(request)
      assert shown =~ @client
      refute Enum.any?(@secrets, &(shown =~ &1))
    end
  end

  describe "exchange_code/2" do
    test "sends the code once and returns who logged in", %{key: key} do
      exp = now() + 60

      change = %{
        "exp" => exp,
        "nbf" => now() - 1,
        "azp" => @client,
        "aud" => ["another", @client],
        "name" => "Pessoa Inventada",
        "email" => "pessoa@example.com",
        "email_verified" => "true",
        "amr" => ["passwd", "captcha"],
        "reliability_info" => %{"level" => "gold"}
      }

      issuer = serve(key, &signed(claims(&1, change), key))

      assert exchange(String.trim_trailing(issuer, "/")) ==
               {:ok,
                %Session{
                  sub: @id_claim,
                  issuer: issuer,
                  expires_at: exp,
                  name: "Pessoa Inventada",
                  email: "pessoa@example.com",
                  email_verified: true,
                  amr: ["passwd", "captcha"],
                  level: "gold"
                }}

      assert [{"POST /token", token_head, form}, {"GET /jwk", jwk_head, ""}] = requests()
      basic = Base.encode64("#{@client}:invented-secret")
      assert token_head =~ "authorization: Basic #{basic}\r\n"
      assert token_head =~ "content-type: application/x-www-form-urlencoded\r\n"
      refute jwk_head =~ "authorization"

      assert URI.decode_query(form) == %{
               "grant_type" => "authorization_code",
               "code" => "invented-code",
               "redirect_uri" => "https://app.example/back",
               "code_verifier" => @verifier
             }
    end

    test "reads the optional claims", %{key: key} do
      for {change, verified, level} <- [
            {%{}, nil, nil},
            {%{"email_verified" => false}, false, nil},
            {%{"email_verified" => "false"}, false, nil},
            {%{"email_verified" => true}, true, nil},
            {%{
               "email_verified" => 1,
               "name" => 1,
               "email" => nil,
               "amr" => [1],
               "reliability_info" => nil
             }, nil, nil},
            {%{"amr" => "passwd", "reliability_info" => %{"level" => "silver"}}, nil, "silver"}
          ] do
        issuer = serve(key, &signed(claims(&1, change), key))

        assert {:ok,
                %Session{
                  email_verified: ^verified,
                  level: ^level,
                  name: nil,
                  email: nil,
                  amr: nil
                }} = exchange(issuer)
      end
    end

    test "refuses a state of another session before any request", %{key: key} do
      issuer = serve(key, fn _issuer -> "x" end)
      result = exchange(issuer, state: "state-2")
      assert failure(result) == {:invalid_input, "govbr.R4", "state"}
      assert requests() == []
    end

    test "needs every argument, and only its own options", %{key: key} do
      issuer = serve(key, fn _issuer -> "x" end)

      for {name, field} <- [
            client_id: "clientId",
            client_secret: "clientSecret",
            redirect_uri: "redirectUri",
            code: "code",
            state: "state",
            expected_state: "expectedState",
            expected_nonce: "expectedNonce"
          ] do
        result = exchange(issuer, [{name, ""}])
        assert failure(result) == {:invalid_argument, "govbr.R4", field}
      end

      assert failure(exchange(issuer, code_verifier: "short")) ==
               {:invalid_argument, "govbr.R3", "codeVerifier"}

      assert failure(exchange("https://evil.example/")) ==
               {:invalid_argument, "govbr.R1", "issuer"}

      assert failure(Govbr.exchange_code(%{code: "invented-code"})) ==
               {:invalid_argument, "govbr.R4", "request"}

      for {opts, rule, field} <- [
            {[timeout: 0], "C-NET-2", "timeout"},
            {[base_url: "https://evil.example"], "C-OPT-1", "base_url"},
            {:none, "C-OPT-1", "options"}
          ] do
        result = exchange(issuer, [], opts)
        assert failure(result) == {:invalid_argument, rule, field}
      end

      assert requests() == []
    end

    test "refuses a token with a bad claim", %{key: key} do
      for change <- [
            %{"nonce" => "nonce-2"},
            %{"nonce" => :absent},
            %{"aud" => "another"},
            %{"aud" => ["another"]},
            %{"aud" => :absent},
            %{"azp" => "another"},
            %{"azp" => nil},
            %{"iss" => "https://evil.example/"},
            %{"iss" => :no_slash},
            %{"exp" => now() - 1},
            %{"exp" => now()},
            %{"exp" => :absent},
            %{"exp" => "#{now() + 60}"},
            %{"nbf" => now() + 60},
            %{"nbf" => "0"},
            %{"sub" => :absent},
            %{"sub" => " "},
            %{"sub" => 191}
          ] do
        issuer = serve(key, &signed(claims(&1, change), key))
        assert {change, refusal(issuer)} == {change, {:upstream, "govbr.R6", nil}}
      end
    end

    test "refuses a token with a bad header, key or signature", %{key: key, other: other} do
      pem =
        :public_key.pem_encode([:public_key.pem_entry_encode(:SubjectPublicKeyInfo, public(key))])

      embedded = jwk(other)

      for {name, token} <- [
            {"alg none", &"#{json64(%{alg: "none", kid: "rsa1"})}.#{json64(claims(&1))}."},
            {"HS256 with the public key as the secret", &signed_with_secret(claims(&1), pem)},
            {"RS512", &signed(claims(&1), key, %{"alg" => "RS512"}, :sha512)},
            {"RS512 in the header only", &signed(claims(&1), key, %{"alg" => "RS512"})},
            {"unknown kid", &signed(claims(&1), key, %{"kid" => "rsa2"})},
            {"no kid", &signed(claims(&1), key, %{"kid" => :absent})},
            {"a kid that is not text", &signed(claims(&1), key, %{"kid" => 1})},
            {"a crit extension", &signed(claims(&1), key, %{"crit" => ["x"], "x" => 1})},
            {"another key", &signed(claims(&1), other)},
            {"a key inside the token", &signed(claims(&1), other, %{"jwk" => embedded})},
            {"a key address inside the token",
             &signed(claims(&1), other, %{"jku" => &1 <> "evil", "x5u" => &1 <> "evil"})},
            {"changed claims", &changed(signed(claims(&1), key), claims(&1))},
            {"claims that are not an object", fn _issuer -> signed([], key) end},
            {"not a token", fn _issuer -> "x" end}
          ] do
        issuer = serve(key, token)
        assert {name, refusal(issuer)} == {name, {:upstream, "govbr.R6", nil}}
        assert ["POST /token", "GET /jwk"] = for({line, _head, _body} <- requests(), do: line)
      end
    end

    test "refuses an RSA key under 2048 bits, and a key list of the wrong shape", context do
      %{key: key, other: other, weak: weak} = context
      good = jwk(key)
      issuer = serve(weak, &signed(claims(&1), weak))
      assert refusal(issuer) == {:upstream, "govbr.R6", nil}

      # With the exponent 1, the padded hash is its own signature.
      forged = fn issuer ->
        token = signed(claims(issuer), key)
        [header, payload, _signature] = String.split(token, ".")
        hash = :crypto.hash(:sha256, header <> "." <> payload)
        prefix = Base.decode16!("3031300D060960864801650304020105000420")
        padded = <<0, 1>> <> :binary.copy(<<255>>, 202) <> <<0>> <> prefix <> hash
        Enum.join([header, payload, b64(padded)], ".")
      end

      reply = response("200 OK", JSON.encode!(%{keys: [%{good | "e" => "AQ"}]}))
      assert refusal(serve(key, forged, jwk: reply)) == {:upstream, "govbr.R6", nil}

      for keys <- [
            %{},
            %{keys: 1},
            %{keys: [1]},
            %{keys: [good, jwk(other)]},
            %{keys: [%{good | "n" => 1}]},
            %{keys: [%{good | "use" => "enc"}]},
            %{keys: [%{good | "alg" => "RS512"}]},
            %{keys: [%{"kty" => "oct", "kid" => "rsa1", "k" => "AAAA"}]}
          ] do
        reply = response("200 OK", JSON.encode!(keys))
        issuer = serve(key, &signed(claims(&1), key), jwk: reply)
        assert {keys, refusal(issuer)} == {keys, {:upstream, "govbr.R6", nil}}
      end
    end

    test "maps the status of the token address, with no retry and no redirect", %{key: key} do
      for {status, expected} <- [
            {"400 Bad", {:invalid_input, "govbr.R5", "code"}},
            {"401 Bad", {:auth, "govbr.R5", nil}},
            {"403 Bad", {:auth, "govbr.R5", nil}},
            {"404 Bad", {:upstream, "govbr.R5", nil}},
            {"429 Bad", {:rate_limited, "C-ERR-2", nil}},
            {"503 Bad", {:upstream, "govbr.R5", nil}},
            {"201 Created", {:upstream, "govbr.R5", nil}},
            {"307 Moved\r\nLocation: /elsewhere", {:upstream, "govbr.R5", nil}}
          ] do
        issuer = serve(key, nil, token: response(status, "{}"))
        assert {status, refusal(issuer)} == {status, expected}
        assert length(requests()) == 1
      end
    end

    test "refuses a token reply of the wrong shape, or over 1 MiB", %{key: key} do
      for body <- ["", "null", "[]", "{}", ~s({"id_token":1}), ~S({"id_token":"x","y":"\ud800"})] do
        issuer = serve(key, nil, token: response("200 OK", body))
        assert refusal(issuer) == {:upstream, "govbr.R5", nil}
      end

      body = String.duplicate(" ", 1024 * 1024 + 1)
      issuer = serve(key, nil, token: response("200 OK", body))
      assert refusal(issuer) == {:upstream, "C-ERR-2", nil}
    end

    test "raises upstream when the key address fails", %{key: key} do
      reply = response("500 Bad", "")
      issuer = serve(key, &signed(claims(&1), key), jwk: reply)
      assert refusal(issuer) == {:upstream, "govbr.R5", nil}
    end

    test "gives network when nothing listens, and timeout when no reply comes", %{key: key} do
      assert refusal("http://127.0.0.1:1/") == {:network, "C-ERR-2", nil}

      issuer = serve(key, nil, token: "")
      result = exchange(issuer, [], timeout: 200)
      assert failure(result) == {:timeout, "C-ERR-2", nil}
    end
  end

  defp authorization(change \\ []) do
    struct!(
      %AuthorizationRequest{
        client_id: @client,
        redirect_uri: "https://app.example/back?a=1&b=2",
        state: "state-1",
        nonce: "nonce-1",
        code_verifier: @verifier
      },
      change
    )
  end

  defp exchange_request(issuer, change \\ []) do
    struct!(
      %ExchangeRequest{
        client_id: @client,
        client_secret: "invented-secret",
        redirect_uri: "https://app.example/back",
        code: "invented-code",
        state: "state-1",
        expected_state: "state-1",
        expected_nonce: "nonce-1",
        code_verifier: @verifier,
        issuer: issuer
      },
      change
    )
  end

  defp authorize(change \\ []) do
    change
    |> authorization()
    |> Govbr.authorization_url()
  end

  defp exchange(issuer, change \\ [], opts \\ []) do
    issuer
    |> exchange_request(change)
    |> Govbr.exchange_code(opts)
  end

  defp refusal(issuer) do
    result = exchange(issuer)
    failure(result)
  end

  # Kind, rule and field of the error, after a check that nothing secret is in it (govbr.R8).
  defp failure({:error, %Error{} = error}) do
    shown = inspect(error, structs: false)
    refute Enum.any?(@secrets, &(shown =~ &1))
    {error.kind, error.rule, error.field}
  end

  defp claims(issuer, change \\ %{}) do
    all =
      Map.merge(
        %{
          "iss" => issuer,
          "aud" => @client,
          "sub" => @id_claim,
          "nonce" => "nonce-1",
          "exp" => now() + 60
        },
        change
      )

    case all do
      %{"iss" => :no_slash} -> %{all | "iss" => String.trim_trailing(issuer, "/")}
      _other -> all
    end
  end

  defp signed(payload, key, header \\ %{}, digest \\ :sha256) do
    header = Map.merge(%{"alg" => "RS256", "kid" => "rsa1"}, header)
    input = "#{json64(header)}.#{json64(payload)}"
    "#{input}.#{b64(:public_key.sign(input, digest, key))}"
  end

  defp signed_with_secret(payload, secret) do
    input = "#{json64(%{alg: "HS256", kid: "rsa1"})}.#{json64(payload)}"
    "#{input}.#{b64(:crypto.mac(:hmac, :sha256, secret, input))}"
  end

  defp changed(token, claims) do
    [head, _payload, signature] = String.split(token, ".")
    "#{head}.#{json64(%{claims | "sub" => "00000000272"})}.#{signature}"
  end

  defp now, do: System.os_time(:second)
end
