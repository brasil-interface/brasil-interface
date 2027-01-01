defmodule BrasilInterface.Apis.ReceivedInvoiceServer do
  # The certificates, the shared cases and the local TLS server of the received-invoice tests. test_helper.exs
  # loads this file. Every company, key and certificate is invented, and new in each run. How to read the cases
  # is in `about`, at the top of their file.
  import ExUnit.Assertions

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.ReceivedInvoice
  alias BrasilInterface.ReceivedInvoice.GetByKeyRequest
  alias BrasilInterface.ReceivedInvoice.GetByNsuRequest
  alias BrasilInterface.ReceivedInvoice.ListSinceRequest

  @cases "../../../../../spec/domains/receivedInvoice/cases.json"
         |> Path.expand(__DIR__)
         |> File.read!()
         |> JSON.decode!()
  @company "EMPRESA INVENTADA:12ABC34501DE35"
  @common_name {2, 5, 4, 3}
  @san {2, 5, 29, 17}
  @basic_constraints {2, 5, 29, 19}
  @ecdsa_sha256 {1, 2, 840, 10_045, 4, 3, 2}
  # The curve of the company key, in DER.
  @p256 <<0x2A, 0x86, 0x48, 0xCE, 0x3D, 3, 1, 7>>
  @functions %{
    "listSince" => {:list_since, ListSinceRequest},
    "getByNsu" => {:get_by_nsu, GetByNsuRequest},
    "getByKey" => {:get_by_key, GetByKeyRequest}
  }

  @spec cases() :: map()
  def cases, do: @cases

  @spec company() :: String.t()
  def company, do: @company

  # The certificates of this run, each with its name, DER and key.
  @spec invented() :: map()
  def invented, do: once(:certificates, &make/0)

  # Their PEM texts, by the names of the cases.
  @spec pems() :: %{String.t() => String.t()}
  def pems, do: once(:pems, &make_pems/0)

  defp once(name, make) do
    :persistent_term.get({__MODULE__, name}, nil) ||
      :global.trans({{__MODULE__, name}, self()}, fn ->
        with nil <- :persistent_term.get({__MODULE__, name}, nil) do
          made = make.()
          :persistent_term.put({__MODULE__, name}, made)
          made
        end
      end)
  end

  defp make do
    root = issue("Invented Company Root CA")
    middle = issue("Invented Company CA", issuer: root)
    server_root = issue("Invented Server CA")

    %{
      root: root,
      middle: middle,
      company: issue(@company, issuer: middle),
      stranger: issue("OUTRA EMPRESA INVENTADA", issuer: middle),
      weak: issue(@company, issuer: middle, key: rsa(1024)),
      server_root: server_root,
      server: issue("127.0.0.1", issuer: server_root, san: {:iPAddress, <<127, 0, 0, 1>>})
    }
  end

  @spec rsa(pos_integer()) :: tuple()
  def rsa(bits), do: :public_key.generate_key({:rsa, bits, 65_537})

  @spec ec(atom()) :: tuple()
  def ec(curve), do: :public_key.generate_key({:namedCurve, curve})

  # A certificate of `name`, signed by the issuer (an EC key), or by itself. A name that ends in CA is of an authority.
  @spec issue(String.t(), keyword()) :: map()
  def issue(name, opts \\ []) do
    key = opts[:key] || ec(:secp256r1)
    issuer = opts[:issuer] || %{name: name, key: key}
    algorithm = opts[:algorithm] || {:SignatureAlgorithm, @ecdsa_sha256, :asn1_NOVALUE}

    tbs =
      {:OTPTBSCertificate, :v3, System.unique_integer([:positive]), algorithm,
       name_of(issuer.name), {:Validity, hours_from_now(-1), hours_from_now(1)}, name_of(name),
       public_info(key), :asn1_NOVALUE, :asn1_NOVALUE, extensions(name, opts[:san])}

    %{name: name, der: :public_key.pkix_sign(tbs, issuer.key), key: key}
  end

  defp extensions(name, san) do
    basic = {:Extension, @basic_constraints, true, {:BasicConstraints, true, :asn1_NOVALUE}}
    authority = if String.ends_with?(name, "CA"), do: [basic], else: []
    all = if san, do: [{:Extension, @san, false, [san]} | authority], else: authority
    if all == [], do: :asn1_NOVALUE, else: all
  end

  defp name_of(name),
    do: {:rdnSequence, [[{:AttributeTypeAndValue, @common_name, {:utf8String, name}}]]}

  defp hours_from_now(count) do
    at = DateTime.add(DateTime.utc_now(), count, :hour)
    text = Calendar.strftime(at, "%y%m%d%H%M%SZ")
    {:utcTime, String.to_charlist(text)}
  end

  defp public_info(key) when elem(key, 0) == :RSAPrivateKey do
    {:OTPSubjectPublicKeyInfo, {:PublicKeyAlgorithm, {1, 2, 840, 113_549, 1, 1, 1}, :NULL},
     {:RSAPublicKey, elem(key, 2), elem(key, 3)}}
  end

  defp public_info(
         {:ECPrivateKey, _version, _private, {:namedCurve, curve} = named, point, _more}
       ) do
    algorithm =
      if match?({1, 3, 101, _kind}, curve),
        do: {:PublicKeyAlgorithm, curve, :asn1_NOVALUE},
        else: {:PublicKeyAlgorithm, {1, 2, 840, 10_045, 2, 1}, named}

    {:OTPSubjectPublicKeyInfo, algorithm, {:ECPoint, point}}
  end

  @spec pem(map()) :: String.t()
  def pem(%{der: der}), do: pem_of(:Certificate, der)

  @spec pem_of(atom(), binary()) :: String.t()
  def pem_of(type, der), do: :public_key.pem_encode([{type, der, :not_encrypted}])

  # PKCS 8, or the format of its own algorithm with `type`.
  @spec key_pem(map(), atom()) :: String.t()
  def key_pem(%{key: key}, type \\ :PrivateKeyInfo),
    do: :public_key.pem_encode([:public_key.pem_entry_encode(type, key)])

  # PBES2 with PBKDF2 and AES-256-CBC (RFC 8018).
  defp encrypted_pem(%{key: key}) do
    derivation =
      {:"PBES2-params_keyDerivationFunc", {1, 2, 840, 113_549, 1, 5, 12},
       {:"PBKDF2-params", {:specified, :crypto.strong_rand_bytes(16)}, 2048, :asn1_NOVALUE,
        {:"PBKDF2-params_prf", {1, 2, 840, 113_549, 2, 9}, {:asn1_OPENTYPE, <<5, 0>>}}}}

    encryption =
      {:"PBES2-params_encryptionScheme", {2, 16, 840, 1, 101, 3, 4, 1, 42},
       {:asn1_OPENTYPE, <<4, 16>> <> :crypto.strong_rand_bytes(16)}}

    info = {~c"AES-256-CBC", {:"PBES2-params", derivation, encryption}}

    :public_key.pem_encode([
      :public_key.pem_entry_encode(:PrivateKeyInfo, key, {info, ~c"invented"})
    ])
  end

  # The certificate with another bit at `at`.
  @spec damaged(map(), non_neg_integer()) :: String.t()
  def damaged(%{der: der}, at) do
    <<before::binary-size(at), byte, rest::binary>> = der
    pem_of(:Certificate, <<before::binary, Bitwise.bxor(byte, 1), rest::binary>>)
  end

  # The PKCS 8 of the company with the first `from` changed to `to`.
  defp changed_key(from, to) do
    {:PrivateKeyInfo, der, _cipher} =
      :public_key.pem_entry_encode(:PrivateKeyInfo, invented().company.key)

    changed = String.replace(der, from, to, global: false)
    assert changed != der
    pem_of(:PrivateKeyInfo, changed)
  end

  # Its private value with another last bit, and its public value as it was.
  defp damaged_key(%{key: key}) do
    <<most::binary-size(31), last>> = secret = elem(key, 2)
    changed_key(<<4, 32>> <> secret, <<4, 32, most::binary, Bitwise.bxor(last, 1)>>)
  end

  defp make_pems do
    all = invented()
    version = <<0xA0, 3, 2, 1, 2>>

    Map.merge(@cases["pemTexts"], %{
      "root" => pem(all.root),
      "middle" => pem(all.middle),
      "company" => pem(all.company),
      "stranger" => pem(all.stranger),
      "serverRoot" => pem(all.server_root),
      "companyKey" => key_pem(all.company),
      "damagedKey" => damaged_key(all.company),
      "badCurveKey" => changed_key(@p256, binary_part(@p256, 0, 7) <> <<9>>),
      "strangerKey" => key_pem(all.stranger),
      "companyKeyEncrypted" => encrypted_pem(all.company),
      "rsaKey" => key_pem(%{key: rsa(2048)}),
      "weak" => pem(all.weak),
      "weakKey" => key_pem(all.weak),
      "damaged" => damaged(all.company, 4),
      "brokenMiddle" =>
        String.replace(pem(all.middle), ~r/(BEGIN CERTIFICATE-----\n).{20}/, "\\1AAAA"),
      "badVersion" =>
        pem_of(
          :Certificate,
          String.replace(all.company.der, version, <<0xA0, 3, 2, 1, 9>>, global: false)
        )
    })
  end

  defp made(%{"pem" => names}), do: Enum.map_join(names, &Map.fetch!(pems(), &1))
  defp made(value), do: value

  # The request of a function with the changes of a case, by the field names of the rules.
  @spec request(String.t(), map() | nil) :: struct() | nil
  def request(_fun, nil), do: nil

  def request(fun, change) do
    {_name, module} = @functions[fun]
    {:module, _module} = Code.ensure_loaded(module)
    base = Map.merge(@cases["base"]["request"], @cases["base"][fun])

    fields =
      for {name, value} <- Map.merge(base, change) do
        field = Macro.underscore(name)
        {String.to_existing_atom(field), made(environment(name, value))}
      end

    struct!(module, fields)
  end

  defp environment("environment", "production"), do: :production
  defp environment("environment", "test"), do: :test
  defp environment(_name, value), do: value

  @names %{"baseUrl" => :base_url, "serverCaPem" => :server_ca_pem, "nope" => :nope}

  # The timeout of the cases is in seconds.
  @spec options(map()) :: keyword()
  def options(given) do
    for {name, value} <- given do
      if name == "timeout",
        do: {:timeout, value * 1000},
        else: {Map.fetch!(@names, name), made(value)}
    end
  end

  # The options to ask the server on `port`.
  @spec options_for(:inet.port_number(), map()) :: keyword()
  def options_for(port, change \\ %{}) do
    %{"baseUrl" => "https://127.0.0.1:#{port}/"}
    |> Map.merge(@cases["base"]["options"])
    |> Map.merge(change)
    |> options()
  end

  @spec call(String.t(), term(), keyword()) :: {:ok, term()} | {:error, Error.t()}
  def call(fun, request, opts) do
    {name, _module} = @functions[fun]
    apply(ReceivedInvoice, name, [request, opts])
  end

  @spec list(:inet.port_number(), map()) :: {:ok, term()} | {:error, Error.t()}
  def list(port, change \\ %{}),
    do: call("listSince", request("listSince", change), options_for(port))

  # A result with the field names of the rules.
  @spec plain(term()) :: term()
  def plain(%_struct{} = value) do
    for {name, value} <- Map.from_struct(value), into: %{} do
      {plain(name), plain(value)}
    end
  end

  def plain(values) when is_list(values), do: Enum.map(values, &plain/1)
  def plain(value) when value in [nil, true, false] or is_binary(value), do: value

  def plain(name) when is_atom(name) do
    text = Atom.to_string(name)
    <<first, rest::binary>> = Macro.camelize(text)
    <<first + 32, rest::binary>>
  end

  # The text of a recipe.
  @spec text(map()) :: String.t()
  def text(recipe) do
    text = Map.get(@cases["texts"], recipe["text"], recipe["text"])

    changed =
      Enum.reduce(recipe["replace"] || [], text, fn [from, to], text ->
        assert String.contains?(text, from)
        String.replace(text, from, to, global: false)
      end)

    padded(filled_in(changed, recipe["fill"]), recipe["padTo"] || 0)
  end

  defp filled_in(text, nil), do: text

  defp filled_in(text, [mark, part, times]),
    do: String.replace(text, mark, String.duplicate(part, times), global: false)

  defp padded(text, size), do: text <> String.duplicate(" ", max(size - byte_size(text), 0))

  # The body of a reply of the cases.
  @spec body(map()) :: String.t()
  def body(reply) do
    documents =
      Enum.map_join(reply["documents"] || [], fn document ->
        nsu = attribute("NSU", Map.get(document, "nsu", "000000000000007"))
        schema = attribute("schema", Map.get(document, "schema", "x_v1.01.xsd"))
        content = document["content"] || Base.encode64(:zlib.gzip(text(document)))
        "<docZip#{nsu}#{schema}>#{content}</docZip>"
      end)

    text = text(reply)
    String.replace(text, "{documents}", documents)
  end

  defp attribute(_name, nil), do: ""
  defp attribute(name, value), do: ~s( #{name}="#{value}")

  # What a call must give, with the text of each document in the place of "sent".
  @spec returns(map(), term()) :: term()
  def returns(%{"documents" => sent}, %{"documents" => documents} = page) do
    # A document that the text of the reply has itself comes after these.
    more = List.duplicate(nil, length(documents) - length(sent))
    %{page | "documents" => Enum.zip_with(documents, sent ++ more, &filled/2)}
  end

  def returns(%{"documents" => [sent | _more]}, %{} = document), do: filled(document, sent)
  # A reply that is a text has no document as sent.
  def returns(_reply, value), do: value

  defp filled(%{"xml" => "sent"} = document, sent), do: %{document | "xml" => text(sent)}
  defp filled(document, _sent), do: document

  # A TLS server on a free port of 127.0.0.1 that takes clients of the invented company root. `answer` gets each
  # connection and its request; the test gets {:request, request} for each one. Gives the port.
  @spec serve((term(), map() -> term()), keyword()) :: :inet.port_number()
  def serve(answer, opts \\ []) do
    parent = self()
    all = invented()
    {own, opts} = Keyword.pop(opts, :own, all.server)

    {:PrivateKeyInfo, key, :not_encrypted} =
      :public_key.pem_entry_encode(:PrivateKeyInfo, own.key)

    server =
      spawn_link(fn ->
        {:ok, listen} =
          :ssl.listen(
            0,
            [
              mode: :binary,
              active: false,
              nodelay: true,
              ip: {127, 0, 0, 1},
              certs_keys: [%{cert: [own.der], key: {:PrivateKeyInfo, key}}],
              cacerts: Keyword.get(opts, :cacerts, [all.root.der]),
              verify: :verify_peer,
              fail_if_no_peer_cert: true,
              log_level: :none
            ] ++ Keyword.delete(opts, :cacerts)
          )

        {:ok, {_ip, port}} = :ssl.sockname(listen)
        send(parent, {:port, self(), port})
        accept(listen, parent, answer)
      end)

    assert_receive {:port, ^server, port}, 5_000
    port
  end

  defp accept(listen, parent, answer) do
    {:ok, transport} = :ssl.transport_accept(listen)

    # A handshake that fails is a client that refuses the certificate.
    with {:ok, socket} <- :ssl.handshake(transport, 5_000),
         {:ok, request} <- read(socket, "") do
      {:ok, der} = :ssl.peercert(socket)

      {:ok, [session_resumption: resumed]} =
        :ssl.connection_information(socket, [:session_resumption])

      send(parent, {:request, Map.merge(request, %{client: subject(der), resumed: resumed})})
      answer.(socket, request)
      :ssl.close(socket)
    end

    accept(listen, parent, answer)
  end

  defp subject(der) do
    {:OTPCertificate, tbs, _algorithm, _signature} = :public_key.pkix_decode_cert(der, :otp)
    {:rdnSequence, [[{:AttributeTypeAndValue, @common_name, {:utf8String, name}}]]} = elem(tbs, 6)
    name
  end

  defp read(socket, before) do
    with {:ok, bytes} <- :ssl.recv(socket, 0, 5_000) do
      seen = before <> bytes

      case request_of(:binary.split(seen, "\r\n\r\n")) do
        nil -> read(socket, seen)
        request -> {:ok, request}
      end
    end
  end

  defp request_of([_head]), do: nil

  defp request_of([head, body]) do
    [line | lines] = String.split(head, "\r\n")
    [method, path, _version] = String.split(line, " ")
    headers = Map.new(lines, fn line -> List.to_tuple(String.split(line, ": ", parts: 2)) end)

    if byte_size(body) == String.to_integer(headers["content-length"]),
      do: %{method: method, path: path, headers: headers, body: body}
  end

  # The server of a reply of the cases.
  @spec serve_reply(map(), keyword()) :: :inet.port_number()
  def serve_reply(reply, opts \\ []) do
    body = body(reply)
    more = Enum.map(reply["headers"] || %{}, fn {name, value} -> [name, ": ", value, "\r\n"] end)

    head = [
      "HTTP/1.1 #{reply["status"] || 200} X\r\ncontent-length: #{byte_size(body)}\r\n",
      more
    ]

    serve(fn socket, _request -> :ssl.send(socket, [head, "\r\n", body]) end, opts)
  end

  # How many requests the servers of the test got.
  @spec requests() :: non_neg_integer()
  def requests do
    receive do
      {:request, _request} -> 1 + requests()
    after
      0 -> 0
    end
  end

  # The texts no error shows: those of the cases, and a line of each key and certificate.
  @spec secrets() :: [String.t()]
  def secrets do
    pems = pems()

    @cases["secrets"] ++
      Enum.map(["companyKey", "strangerKey", "company"], fn name ->
        [_begin, line | _rest] = String.split(pems[name], "\n")
        line
      end)
  end

  @spec assert_no_secret(String.t()) :: :ok
  def assert_no_secret(shown) do
    assert Enum.filter(secrets(), &String.contains?(shown, &1)) == []
    :ok
  end

  # Checks an error against the one of a case.
  @spec assert_error(term(), map()) :: :ok
  def assert_error(result, wanted) do
    assert {:error, %Error{} = error} = result
    kind = Atom.to_string(error.kind)
    shown = %{"kind" => kind, "rule" => error.rule, "field" => error.field}
    assert Map.take(shown, Map.keys(wanted)) == Map.take(wanted, Map.keys(shown))
    assert error.retry_after == wanted["retryAfter"]
    assert_says(error.message, wanted)
    assert_no_secret(inspect(error, structs: false) <> Exception.message(error))
  end

  defp assert_says(message, wanted) do
    for text <- wanted["says"] || [], do: assert(message =~ text)
    for text <- wanted["saysNot"] || [], do: refute(message =~ text)
  end
end
