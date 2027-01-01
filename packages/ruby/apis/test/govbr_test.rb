# frozen_string_literal: true

require "test_helper"
require "brasil_interface/apis"
require "socket"

# The gov.br login client against a local server. Every person, client, code and key here is invented, and the keys are
# new in each run.
class GovbrTest < Minitest::Test
  Govbr = BrasilInterface::Govbr
  VERIFIER = "invented-verifier-0123456789-0123456789-abcdef"
  CLIENT = "test-client.example"
  ID_CLAIM = "00000000191"
  HIDDEN = ["invented-secret", "invented-code", VERIFIER, "state-1", "nonce-1", ID_CLAIM, "eyJ"].freeze
  MIB = 1024 * 1024
  KEY = OpenSSL::PKey::RSA.new(2048)
  OTHER = OpenSSL::PKey::RSA.new(2048)
  WEAK = OpenSSL::PKey::RSA.new(1024)
  LOGIN = {client_id: CLIENT, redirect_uri: "https://app.example/back?a=1&b=2", state: "state-1", nonce: "nonce-1",
           code_verifier: VERIFIER}.freeze
  BAD_TOKEN = [:upstream, "govbr.R6", nil].freeze

  def setup
    @requests = []
    @server = TCPServer.new("127.0.0.1", 0)
    @issuer = "http://127.0.0.1:#{@server.addr[1]}/"
    @jwk_reply = [200, JSON.generate(keys: [jwk(KEY, use: "sig", alg: "RS256")])]
    serve(signed(claims))
    @thread = Thread.new { loop { answer(@server.accept) } }
  end

  def teardown
    @thread.kill
    @thread.join
    @server.close
  end

  def answer(socket)
    line = socket.gets.to_s.split
    headers = {}
    while (header = socket.gets) && header != "\r\n"
      name, value = header.chomp.split(": ", 2)
      headers[name.downcase] = value
    end
    @requests << ["#{line[0]} #{line[1]}", headers, socket.read(headers["content-length"].to_i)]
    status, body, extra = (line[1] == "/jwk") ? @jwk_reply : @token_reply
    fields = {"content-length" => body.bytesize, "connection" => "close", **extra.to_h}
    socket.write("HTTP/1.1 #{status} X\r\n", *fields.map { |name, value| "#{name}: #{value}\r\n" }, "\r\n", body)
  rescue Errno::EPIPE, Errno::ECONNRESET
    nil # the client hangs up on a reply over the cap
  ensure
    socket.close
  end

  def b64(bytes)
    [bytes].pack("m0").tr("+/", "-_").delete("=")
  end

  def jwk(key, **change)
    {kty: "RSA", kid: "rsa1", n: b64(key.n.to_s(2)), e: b64(key.e.to_s(2)), **change}
  end

  # Good claims with a change. A change to nil removes the claim.
  def claims(**change)
    {iss: @issuer, aud: CLIENT, sub: ID_CLAIM, nonce: "nonce-1", exp: Time.now.to_i + 60, **change}.compact
  end

  # A token signed with RS256, whatever its header says. A header field of nil is left out.
  def signed(payload, header = {}, key = KEY)
    input = [{alg: "RS256", kid: "rsa1", **header}.compact, payload].map { |part| b64(JSON.generate(part)) }.join(".")
    "#{input}.#{b64(key.sign("SHA256", input))}"
  end

  def serve(token)
    @token_reply = [200, JSON.generate(access_token: "invented", id_token: token)]
  end

  def serve_keys(*keys)
    @jwk_reply = [200, JSON.generate(keys:)]
  end

  def exchange(**change)
    Govbr.exchange_code(client_id: CLIENT, client_secret: "invented-secret", redirect_uri: "https://app.example/back",
      code: "invented-code", state: "state-1", expected_state: "state-1", expected_nonce: "nonce-1",
      code_verifier: VERIFIER, issuer: @issuer, **change)
  end

  # A setting of the program does not turn off the check of the server (govbr.R5; server_check_test.rb).
  def test_each_request_of_the_login_checks_the_server
    given = []
    original = Net::HTTP.method(:start)
    Net::HTTP.define_singleton_method(:start) { |*args, **opts, &block| given << opts and original.call(*args, **opts, &block) }
    exchange

    assert_equal [{use_ssl: false, **BrasilInterface::Apis::Http::CHECKED}] * 2, given.map { |opts| opts.reject { |name, _| name.end_with?("_timeout") } }
  ensure
    Net::HTTP.define_singleton_method(:start, original)
  end

  # Kind, rule and field of the error, after a check that it has no cause and shows nothing secret (govbr.R8).
  def failure
    yield
  rescue BrasilInterface::ApiError => e
    shown = [e.full_message, e.inspect, *e.instance_variables.map { e.instance_variable_get(it).inspect }].join
    raise "the error has a cause" if e.cause
    raise "the error shows a secret" if HIDDEN.any? { shown.include?(it) }

    [e.kind, e.rule, e.field]
  else
    raise "expected an ApiError"
  end

  def test_builds_the_production_address_with_the_challenge_and_not_the_verifier
    url = Govbr.authorization_url(**LOGIN)
    address, query = url.split("?", 2)

    assert_equal "https://sso.acesso.gov.br/authorize", address
    assert_equal({
      "response_type" => "code",
      "client_id" => CLIENT,
      "scope" => "openid email profile govbr_confiabilidades govbr_confiabilidades_idtoken",
      "redirect_uri" => "https://app.example/back?a=1&b=2",
      "nonce" => "nonce-1",
      "state" => "state-1",
      "code_challenge" => b64(Digest::SHA256.digest(VERIFIER)),
      "code_challenge_method" => "S256"
    }, URI.decode_www_form(query).to_h)
    refute_includes url, VERIFIER
  end

  def test_computes_the_challenge_of_rfc_7636_appendix_b
    url = Govbr.authorization_url(**LOGIN, code_verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")

    assert_includes url, "code_challenge=E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM&"
  end

  def test_takes_the_three_issuers_with_or_without_the_final_slash
    [Govbr::STAGING_ISSUER, Govbr::STAGING_ISSUER.chop, "http://127.0.0.1:8080", "http://127.0.0.1:65535/"].each do |issuer|
      assert_operator Govbr.authorization_url(**LOGIN, issuer:), :start_with?, "#{issuer.delete_suffix("/")}/authorize?"
    end
  end

  def test_refuses_any_other_issuer
    ["", "http://sso.acesso.gov.br/", "https://sso.acesso.gov.br//", "https://sso.acesso.gov.br/\n",
      "https://sso.acesso.gov.br.evil.example/", "https://user@sso.acesso.gov.br/", "http://localhost:8080/",
      "http://127.0.0.1/", "http://127.0.0.1:0/", "http://127.0.0.1:65536/", "http://127.0.0.1:8080@evil.example/",
      "http://127.0.0.1:8080/x/", "https://127.0.0.1:8080/", "x\nhttp://127.0.0.1:8080/"].each do |issuer|
      expected = [:invalid_argument, "govbr.R1", "issuer"]

      assert_equal expected, failure { Govbr.authorization_url(**LOGIN, issuer:) }, issuer.inspect
      assert_equal expected, failure { exchange(issuer:) }, issuer.inspect
    end
    assert_empty @requests
  end

  def test_refuses_a_bad_argument_of_the_address_and_names_it
    [
      [{client_id: " "}, "govbr.R2", "clientId"],
      [{redirect_uri: ""}, "govbr.R2", "redirectUri"],
      [{state: ""}, "govbr.R2", "state"],
      [{state: "\xFF"}, "govbr.R2", "state"],
      [{nonce: nil}, "govbr.R2", "nonce"],
      [{scope: "email openid2"}, "govbr.R2", "scope"],
      [{code_verifier: nil}, "govbr.R3", "codeVerifier"],
      [{code_verifier: "a" * 42}, "govbr.R3", "codeVerifier"],
      [{code_verifier: "a" * 129}, "govbr.R3", "codeVerifier"],
      [{code_verifier: "#{"a" * 43}+"}, "govbr.R3", "codeVerifier"],
      [{code_verifier: "#{"a" * 43}\n"}, "govbr.R3", "codeVerifier"]
    ].each do |change, rule, field|
      assert_equal [:invalid_argument, rule, field], failure { Govbr.authorization_url(**LOGIN, **change) }, change.inspect
    end
  end

  def test_returns_who_logged_in
    now = Time.now.to_i
    # No rule reads iat: a clock a little behind must not refuse a login.
    serve(signed(claims(exp: now + 60, nbf: now - 1, iat: now + 30, azp: CLIENT, aud: ["another", CLIENT],
      name: "Pessoa Inventada", email: "pessoa@example.com", email_verified: "true", amr: %w[passwd captcha],
      reliability_info: {level: "gold"})))

    assert_equal Govbr::Session.new(sub: ID_CLAIM, issuer: @issuer, expires_at: now + 60, name: "Pessoa Inventada",
      email: "pessoa@example.com", email_verified: true, amr: %w[passwd captcha], level: "gold"),
      exchange(issuer: @issuer.chop)
  end

  def test_sends_the_code_and_the_client_once_and_then_asks_for_the_keys
    exchange
    (token, sent, body), (keys, asked, _) = @requests

    assert_equal ["POST /token", "GET /jwk"], [token, keys]
    assert_equal ["Basic #{["#{CLIENT}:invented-secret"].pack("m0")}", "application/x-www-form-urlencoded", nil],
      [sent["authorization"], sent["content-type"], asked["authorization"]]
    assert_equal({"grant_type" => "authorization_code", "code" => "invented-code",
      "redirect_uri" => "https://app.example/back", "code_verifier" => VERIFIER}, URI.decode_www_form(body).to_h)
  end

  def test_an_optional_claim_that_is_absent_or_of_another_type_is_nil
    [
      [{}, nil, nil],
      [{email_verified: false}, false, nil],
      [{email_verified: "false"}, false, nil],
      [{email_verified: true}, true, nil],
      [{email_verified: 1, name: 1, amr: [1], reliability_info: 1}, nil, nil],
      [{amr: "passwd", reliability_info: {level: "silver"}}, nil, "silver"]
    ].each do |change, verified, level|
      serve(signed(claims(**change)))
      got = exchange

      assert_equal [verified, level, nil, nil], [got.email_verified, got.level, got.name, got.amr], change.inspect
    end
  end

  def test_refuses_a_state_of_another_session_before_any_request
    assert_equal [:invalid_input, "govbr.R4", "state"], failure { exchange(state: "state-2") }
    assert_empty @requests
  end

  def test_needs_every_argument_of_the_exchange_before_any_request
    {client_id: "clientId", client_secret: "clientSecret", redirect_uri: "redirectUri", code: "code", state: "state",
     expected_state: "expectedState", expected_nonce: "expectedNonce"}.each do |name, field|
      assert_equal [:invalid_argument, "govbr.R4", field], failure { exchange(name => "") }
    end
    assert_empty @requests
  end

  def test_checks_the_verifier_and_the_timeout_before_any_request
    assert_equal [:invalid_argument, "govbr.R3", "codeVerifier"], failure { exchange(code_verifier: "short") }
    assert_equal [:invalid_argument, "C-NET-2", "timeout"], failure { exchange(timeout: 0) }
    assert_empty @requests
  end

  def test_refuses_bad_claims
    now = Time.now.to_i
    [
      {nonce: "nonce-2"}, {nonce: nil}, {aud: "another"}, {aud: ["another"]}, {aud: nil}, {azp: "another"},
      {iss: "https://evil.example/"}, {iss: @issuer.chop}, {iss: nil}, {exp: now - 1}, {exp: nil}, {exp: "99999999999"},
      {nbf: now + 60}, {nbf: true}, {sub: nil}, {sub: " "}, {sub: 191}
    ].each do |change|
      serve(signed(claims(**change)))

      assert_equal BAD_TOKEN, failure { exchange }, change.inspect
    end
    serve(signed([ID_CLAIM]))

    assert_equal BAD_TOKEN, failure { exchange }
  end

  def test_a_global_configuration_of_jwt_does_not_relax_the_checks
    config = JWT.configuration.decode
    config.leeway = 3600
    config.verify_expiration = config.verify_not_before = false
    [{exp: Time.now.to_i - 1}, {nbf: Time.now.to_i + 60}].each do |change|
      serve(signed(claims(**change)))

      assert_equal BAD_TOKEN, failure { exchange }, change.inspect
    end
  ensure
    JWT.configuration.reset!
  end

  def test_refuses_a_bad_header_or_signature
    evil = {jwk: jwk(OTHER), jku: "#{@issuer}evil", x5u: "#{@issuer}evil"}
    none = [{alg: "none", kid: "rsa1"}, claims].map { |part| b64(JSON.generate(part)) }.join(".")
    hmac = [{alg: "HS256", kid: "rsa1"}, claims].map { |part| b64(JSON.generate(part)) }.join(".")
    head, _, signature = signed(claims).split(".")
    [
      signed(claims, {alg: "RS512"}), signed(claims, {alg: "rs256"}), signed(claims, {kid: "rsa2"}),
      signed(claims, {kid: nil}), signed(claims, {kid: 1}), signed(claims, {crit: ["x"], x: 1}),
      signed(claims, {}, OTHER), signed(claims, evil, OTHER), "#{none}.",
      "#{hmac}.#{b64(OpenSSL::HMAC.digest("SHA256", KEY.public_to_pem, hmac))}",
      "#{head}.#{b64(JSON.generate(claims(sub: "00000000272")))}.#{signature}", "#{head}..#{signature}", "x", ""
    ].each do |token|
      @requests.clear
      serve(token)

      assert_equal BAD_TOKEN, failure { exchange }, token
      assert_equal ["POST /token", "GET /jwk"], @requests.map(&:first)
    end
  end

  def test_refuses_keys_without_one_good_public_key_of_that_name
    secret = {d: b64(KEY.d.to_s(2)), p: b64(KEY.p.to_s(2)), q: b64(KEY.q.to_s(2)), dp: b64(KEY.dmp1.to_s(2)),
              dq: b64(KEY.dmq1.to_s(2)), qi: b64(KEY.iqmp.to_s(2))}
    [
      [jwk(KEY, use: "enc")], [jwk(KEY, alg: "RS512")], [jwk(KEY, kty: "oct", k: "AAAA")], [jwk(KEY, n: 1)],
      [jwk(KEY, **secret)], [jwk(KEY), jwk(OTHER)], ["rsa1"], []
    ].each do |keys|
      serve_keys(*keys)

      assert_equal BAD_TOKEN, failure { exchange }, keys.inspect
    end
    ["{}", '{"keys":1}'].each do |body|
      @jwk_reply = [200, body]

      assert_equal BAD_TOKEN, failure { exchange }, body
    end
  end

  def test_a_token_without_kid_does_not_match_a_key_without_kid
    serve(signed(claims, {kid: nil}))
    serve_keys(jwk(KEY).except(:kid))

    assert_equal BAD_TOKEN, failure { exchange }
  end

  def test_refuses_an_rsa_key_under_2048_bits
    serve(signed(claims, {}, WEAK))
    serve_keys(jwk(WEAK))

    assert_equal BAD_TOKEN, failure { exchange }
  end

  # With the exponent 1, the padded hash is its own signature.
  def test_refuses_an_rsa_key_whose_exponent_is_1
    input = signed(claims).rpartition(".").first
    padded = ["0001#{"ff" * 202}003031300d060960864801650304020105000420"].pack("H*") + OpenSSL::Digest.digest("SHA256", input)
    serve("#{input}.#{b64(padded)}")
    serve_keys(jwk(KEY, e: "AQ"))

    assert_equal BAD_TOKEN, failure { exchange }
  end

  def test_nil_is_the_default_of_an_option
    assert_equal Govbr.authorization_url(**LOGIN), Govbr.authorization_url(**LOGIN, scope: nil, issuer: nil)
  end

  def test_only_a_space_separates_scopes
    assert_equal [:invalid_argument, "govbr.R2", "scope"], failure { Govbr.authorization_url(**LOGIN, scope: "email\topenid") }
  end

  def test_maps_the_status_of_the_token_address_with_no_retry_and_no_redirect
    {201 => [:upstream, "govbr.R5", nil], 307 => [:upstream, "govbr.R5", nil], 400 => [:invalid_input, "govbr.R5", "code"],
     401 => [:auth, "govbr.R5", nil], 403 => [:auth, "govbr.R5", nil], 404 => [:upstream, "govbr.R5", nil],
     429 => [:rate_limited, "C-ERR-2", nil], 503 => [:upstream, "govbr.R5", nil]}.each do |status, expected|
      @requests.clear
      @token_reply = [status, "", {"location" => "#{@issuer}elsewhere"}]

      assert_equal expected, failure { exchange }, status.to_s
      assert_equal 1, @requests.size
    end
  end

  def test_refuses_a_reply_of_the_wrong_shape
    ["", "null", "[]", "{}", '{"id_token":1}', '{"id_token":"x","y":"\ud800"}'].each do |body|
      @token_reply = [200, body]

      assert_equal [:upstream, "govbr.R5", nil], failure { exchange }, body
    end
    serve(signed(claims))
    @jwk_reply = [500, ""]

    assert_equal [:upstream, "govbr.R5", nil], failure { exchange }
  end

  def test_takes_a_reply_of_1_mib_and_refuses_one_byte_more
    good = @token_reply[1]
    @token_reply = [200, good.ljust(MIB)]

    assert_equal ID_CLAIM, exchange.sub
    @token_reply = [200, good.ljust(MIB + 1)]

    assert_equal [:upstream, "C-ERR-2", nil], failure { exchange }
  end

  def test_a_broken_reply_or_connection_leaves_no_cause_in_the_error
    good = @token_reply[1]
    @token_reply = [200, "#{good}\xFF"]

    assert_equal [:upstream, "C-ERR-2", nil], failure { exchange }
    @token_reply = [200, good, {"content-length" => good.bytesize + 1}]

    assert_equal [:network, "C-ERR-2", nil], failure { exchange }
    assert_equal [:network, "C-ERR-2", nil], failure { exchange(issuer: "http://127.0.0.1:1/") }
  end
end
