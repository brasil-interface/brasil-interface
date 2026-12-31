# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.ReceivedInvoiceTest do
  # What each language tests on its own: the addresses, the wire, the TLS, the certificate and the key, hostile
  # documents, and what is not shown or written. Not async: the resolver, the trust store, the environment, the
  # log and the atom count are global.
  use ExUnit.Case, async: false

  import BrasilInterface.Apis.ReceivedInvoiceServer
  import ExUnit.CaptureLog

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Transport
  alias BrasilInterface.Apis.Xml
  alias BrasilInterface.ReceivedInvoice
  alias BrasilInterface.ReceivedInvoice.Document
  alias BrasilInterface.ReceivedInvoice.ListSinceRequest

  @cases BrasilInterface.Apis.ReceivedInvoiceServer.cases()
  @mebibyte 1024 * 1024
  @network %{"kind" => "network", "rule" => "C-ERR-2", "field" => nil}
  @upstream %{"kind" => "upstream", "rule" => "C-ERR-2", "field" => nil}
  @timeout %{"kind" => "timeout", "rule" => "C-ERR-2", "field" => nil}
  @tax_id %{"kind" => "invalid_input", "rule" => "receivedInvoice.R3", "field" => "taxId"}
  @empty %{"text" => "empty"}

  defp refused(field),
    do: %{"kind" => "invalid_argument", "rule" => "receivedInvoice.R2", "field" => field}

  # The result of a call and the Transport.request/4 it made, with a resolver that reads the hosts file only:
  # a broken check reaches no real address.
  defp traced(call) do
    previous = :inet_db.res_option(:lookup)
    {:module, _module} = Code.ensure_loaded(Transport)
    :ok = :inet_db.set_lookup([:file])
    :erlang.trace_pattern({Transport, :request, 4}, true, [:global])
    :erlang.trace(:all, true, [:call, :set_on_spawn])

    try do
      task = Task.async(call)
      result = Task.await(task, :infinity)
      {result, asked()}
    after
      :erlang.trace(:all, false, [:call, :set_on_spawn])
      :erlang.trace_pattern({Transport, :request, 4}, false, [:global])
      :ok = :inet_db.set_lookup(previous)
    end
  end

  defp asked do
    receive do
      {:trace, _pid, :call, {Transport, :request, arguments}} -> [arguments | asked()]
    after
      100 -> []
    end
  end

  describe "addresses" do
    for given <- @cases["addresses"] do
      @given given
      test given["id"] do
        request = request("listSince", @given["request"])
        {result, asked} = traced(fn -> call("listSince", request, options(@given["options"])) end)
        expect = @given["expect"]

        assert_error(result, expect["error"] || %{"kind" => "network"})
        urls = for [client, path | _rest] <- asked, do: client.base_url <> path
        assert urls == List.wrap(expect["url"])
      end
    end

    test "the real address trusts the roots of the platform, and checks the name" do
      request = request("listSince", %{})

      {result, [[client | arguments]]} = traced(fn -> call("listSince", request, []) end)

      assert_error(result, @network)
      all = invented()
      root = Path.join(System.tmp_dir!(), "invented-root-#{System.unique_integer([:positive])}")

      on_exit(fn ->
        :public_key.cacerts_clear()
        File.rm(root)
      end)

      for {trusted, name, wanted} <- [
            {all.server_root, ~c"localhost", :ok},
            {all.server_root, ~c"evil.example", :error},
            {all.root, ~c"localhost", :error}
          ] do
        File.write!(root, pem(trusted))
        :ok = :public_key.cacerts_load(root)
        own = issue("a server", issuer: all.server_root, san: {:dNSName, name})
        client = %{client | base_url: "https://localhost:#{serve_reply(@empty, own: own)}"}
        assert {^wanted, _value} = apply(Transport, :request, [client | arguments])
        assert requests() == if(wanted == :ok, do: 1, else: 0)
      end
    end

    test "a fake server is not trusted by a root of the platform" do
      root = Path.join(System.tmp_dir!(), "invented-root-#{System.unique_integer([:positive])}")
      File.write!(root, pem(invented().server_root))
      :ok = :public_key.cacerts_load(root)

      on_exit(fn ->
        :public_key.cacerts_clear()
        File.rm(root)
      end)

      port = serve_reply(@empty)
      options = options_for(port, %{"serverCaPem" => %{"pem" => ["root"]}})
      assert_error(call("listSince", request("listSince", %{}), options), @network)
      assert requests() == 0
    end
  end

  describe "the wire" do
    test "a server of another root or host gets no request" do
      own_root = issue("Another CA")

      for {issuer, address} <- [
            {own_root, <<127, 0, 0, 1>>},
            {invented().server_root, <<127, 0, 0, 2>>}
          ] do
        own = issue("127.0.0.1", issuer: issuer, san: {:iPAddress, address})
        assert_error(list(serve_reply(@empty, own: own)), @network)
        assert requests() == 0
      end
    end

    test "a broken reply is one request, and says nothing" do
      body = body(@empty)

      for {reply, wanted} <- [
            {"", @network},
            {"HTTP/1.1 200 X\r\ncontent-length: 99999\r\n\r\n" <> body, @network},
            {"HTTP/1.1 200 X\r\n\r\n" <> body <> <<0xFF>>, @upstream}
          ] do
        port = serve(fn socket, _request -> :ssl.send(socket, reply) end)
        assert_error(list(port), wanted)
        assert requests() == 1
      end
    end

    test "a reply with no end is read up to 16 MiB" do
      parent = self()

      port =
        serve(fn socket, _request ->
          :ok = :ssl.send(socket, "HTTP/1.1 200 X\r\n\r\n")
          piece = String.duplicate(" ", @mebibyte)

          send(parent, {:sent, sent(socket, piece, 0)})
        end)

      assert_error(list(port), @upstream)
      # What the sockets hold comes on top of the 16.
      assert_receive {:sent, sent} when sent in 16..32, 5_000
    end

    test "the time limit is for the whole reply" do
      for head <- ["", "HTTP/1.1 200 X\r\ncontent-length: 999\r\n\r\n"] do
        port = serve(fn socket, _request -> drip(socket, head) end)
        options = options_for(port, %{"timeout" => 1})

        {time, result} =
          :timer.tc(fn -> call("listSince", request("listSince", %{}), options) end)

        assert_error(result, @timeout)
        assert time in 1_000_000..3_000_000
        assert requests() == 1
      end
    end

    test "the reading of the reply is under the time limit too" do
      # OTP takes quadratic time for the attributes of one element.
      attributes = Enum.map_join(1..60_000, fn at -> " a#{at}='1'" end)
      port = serve_reply(%{"text" => "<a#{attributes}/>"})
      options = options_for(port, %{"timeout" => 1})
      assert_error(call("listSince", request("listSince", %{}), options), @timeout)
      assert requests() == 1
    end

    test "the client options are used" do
      port = serve_reply(@empty)
      options = [{:user_agent, "invented"} | options_for(port)]
      assert {:ok, _page} = call("listSince", request("listSince", %{}), options)

      assert_received {:request,
                       %{headers: %{"user-agent" => "invented", "accept" => "text/xml"}}}
    end

    test "each call shows its own certificate" do
      port = serve_reply(@empty, versions: [:"tlsv1.2"])
      stranger = %{"pem" => ["stranger", "middle"]}
      key = %{"pem" => ["strangerKey"]}

      for {change, name} <- [
            {%{}, company()},
            {%{}, company()},
            {%{"certificatePem" => stranger, "privateKeyPem" => key}, "OUTRA EMPRESA INVENTADA"}
          ] do
        assert {:ok, _page} = list(port, change)
        assert_received {:request, %{client: ^name, resumed: false}}
      end
    end
  end

  # How many times a piece could be sent, up to 64.
  defp sent(_socket, _piece, 64), do: 64

  defp sent(socket, piece, count),
    do: if(:ssl.send(socket, piece) == :ok, do: sent(socket, piece, count + 1), else: count)

  defp drip(socket, piece) do
    if :ssl.send(socket, piece) == :ok do
      Process.sleep(50)
      drip(socket, if(piece == "", do: "", else: " "))
    end
  end

  describe "the certificate and the key" do
    test "a key has one of three formats, and is RSA, EC or Ed25519" do
      all = invented()
      rsa = issue(company(), issuer: all.middle, key: rsa(2048))
      edwards = issue(company(), issuer: all.middle, key: ec(:ed25519))

      for {own, type} <- [
            {all.company, :ECPrivateKey},
            {rsa, :RSAPrivateKey},
            {rsa, :PrivateKeyInfo},
            {edwards, :PrivateKeyInfo}
          ] do
        change = %{
          "certificatePem" => pem(own) <> pem(all.middle),
          "privateKeyPem" => key_pem(own, type)
        }

        assert {:ok, _page} = list(serve_reply(@empty), change)
        assert_received {:request, %{client: name}}
        assert name == company()
      end
    end

    test "a text that is not whole blocks of the right kind is refused" do
      %{"company" => own, "middle" => middle, "companyKey" => key} = pems()

      for text <- [
            nil,
            5,
            "",
            String.trim_trailing(own) <> middle,
            own <> "x" <> middle,
            own <> "-----BEGIN CERTIFICATE-----\n" <> middle,
            own <> "-----BEGIN X-----\n" <> middle,
            own <> String.replace(middle, "\n", "\nProc-Type: 4,ENCRYPTED\n\n", global: false)
          ] do
        assert_error(list(1, %{"certificatePem" => text}), refused("certificatePem"))
      end

      old = key_pem(invented().company, :ECPrivateKey)

      for text <- [
            nil,
            "no key",
            String.trim_trailing(middle) <> key,
            String.replace(old, "\n", "\nProc-Type: 4,ENCRYPTED\n\n", global: false),
            String.replace(old, "\n", "\nProc-Type: 4,ENCRYPTED\nDEK-Info: AES-128-CBC,00\n\n",
              global: false
            ),
            pem_of(:PrivateKeyInfo, :crypto.strong_rand_bytes(64)),
            pem_of(:RSAPrivateKey, :crypto.strong_rand_bytes(64))
          ] do
        # In its turn: before the tax id (receivedInvoice.R3).
        assert_error(
          list(1, %{"privateKeyPem" => text, "taxId" => "bad"}),
          refused("privateKeyPem")
        )
      end
    end

    test "a certificate damaged at any byte is a bad argument, or refused by the server" do
      %{company: own, middle: middle} = invented()
      # OTP raises on some damage, and exits on some of a name like this one.
      named = issue("Invented Named CA", issuer: middle, san: {:dNSName, ~c"example"})
      port = serve_reply(@empty)

      for {target, chain, wanted} <- [
            {own, &(&1 <> pem(middle)), [nil, "certificatePem", "privateKeyPem"]},
            {named, &(pem(own) <> &1), [nil, "certificatePem"]}
          ] do
        {fields, log} =
          with_log(fn ->
            for at <- 0..(byte_size(target.der) - 1) do
              damaged = damaged(target, at)

              case list(port, %{"certificatePem" => chain.(damaged)}) do
                {:error, %Error{kind: :invalid_argument, field: field}} -> field
                {:error, %Error{kind: :network}} -> nil
                {:ok, _page} -> nil
              end
            end
          end)

        assert Enum.count(fields, &(&1 != nil)) > 50
        assert MapSet.new(fields) == MapSet.new(wanted)
        assert log == ""
      end
    end

    test "a certificate that the TLS refuses comes last" do
      %{company: own, middle: middle} = invented()
      # An X25519 key signs nothing, and :ssl crashes on a signature it does not know.
      odd_key = pem(issue(company(), issuer: middle, key: ec(:x25519)))
      name = <<6, 8, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 4, 3>>
      unknown = String.replace(own.der, name <> <<2>>, name <> <<9>>)

      for odd <- [odd_key, pem_of(:Certificate, unknown)] do
        change = %{"certificatePem" => odd, "privateKeyPem" => key_pem(own)}
        assert_error(list(1, Map.put(change, "taxId", "bad")), @tax_id)
        assert_error(list(1, change), refused("certificatePem"))
      end
    end

    test "a certificate signed with RSA-PSS is no bad argument" do
      sha256 = {:HashAlgorithm, {2, 16, 840, 1, 101, 3, 4, 2, 1}, :NULL}
      mask = {:MaskGenAlgorithm, {1, 2, 840, 113_549, 1, 1, 8}, sha256}
      parameters = {:"RSASSA-PSS-params", sha256, mask, 32, 1}

      own =
        issue(company(),
          key: rsa(2048),
          algorithm: {:SignatureAlgorithm, {1, 2, 840, 113_549, 1, 1, 10}, parameters}
        )

      # OpenSSL takes it. The TLS server of OTP does not, so nothing answers here.
      change = %{"certificatePem" => pem(own), "privateKeyPem" => key_pem(own)}
      assert_error(list(1, change), @network)
    end
  end

  test "another request, or none, is a bad argument" do
    wanted = %{"kind" => "invalid_argument", "rule" => "receivedInvoice.R3", "field" => "request"}

    for {fun, other} <- [
          {"listSince", "getByNsu"},
          {"getByNsu", "getByKey"},
          {"getByKey", "listSince"}
        ],
        request <- [request(other, %{}), %{}, nil] do
      assert_error(call(fun, request, []), wanted)
    end

    assert {:error, %Error{rule: "C-OPT-1", field: "options"}} =
             ReceivedInvoice.list_since(nil, :none)

    port = serve_reply(@empty)

    after_nsu = %{
      "kind" => "invalid_argument",
      "rule" => "receivedInvoice.R3",
      "field" => "afterNsu"
    }

    assert_error(list(port, %{"afterNsu" => false}), after_nsu)
  end

  describe "the numbers" do
    test "a value of over 256 characters is refused" do
      port = serve_reply(@empty)
      tax_id = "12ABC34501DE35"
      assert {:ok, _page} = list(port, %{"taxId" => String.pad_trailing(tax_id, 256)})
      assert_error(list(port, %{"taxId" => String.pad_trailing(tax_id, 257)}), @tax_id)
    end

    test "only ASCII letters are letters" do
      # U+0131 is `I` in capitals, and 12ABC3450IDE has a valid pair of digits.
      for digits <- 0..99 do
        tax_id = "12ABC3450\u0131DE" <> String.pad_leading("#{digits}", 2, "0")
        assert_error(list(1, %{"taxId" => tax_id}), @tax_id)
      end
    end
  end

  # The document of a docZip with these bytes.
  defp unzipped(bytes) do
    zipped = Xml.parse("<docZip>#{Base.encode64(bytes)}</docZip>")
    Document.read(zipped)
  end

  describe "hostile documents" do
    test "a gzip that is cut or has more after it is unreadable" do
      whole = :zlib.gzip("<a/>")
      assert unzipped(whole).type == :other

      for size <- 0..(byte_size(whole) - 1),
          do: assert(unzipped(binary_part(whole, 0, size)).xml == nil)

      for more <- [
            <<0>>,
            <<0x1F>>,
            <<0x1F, 0x8B>>,
            binary_part(whole, 0, 10),
            :zlib.compress("x")
          ],
          do: assert(unzipped(whole <> more).xml == nil)

      assert unzipped(:zlib.compress("<a/>")).xml == nil
      assert %{xml: "", type: :unreadable} = unzipped(:zlib.gzip(""))
    end

    test "a gzip of 512 MiB is read up to the limit" do
      spaces = String.duplicate(" ", @mebibyte)
      member = :zlib.gzip(spaces)
      bomb = String.duplicate(member, 512)
      :erlang.garbage_collect()
      before = :erlang.memory(:total)
      {time, document} = :timer.tc(fn -> unzipped(bomb) end)
      assert document.xml == nil
      assert time < 2_000_000
      assert :erlang.memory(:total) - before < 128 * @mebibyte
    end

    test "hostile XML takes neither the memory nor the time" do
      many = fn part, size -> String.duplicate(part, div(size, byte_size(part))) end
      half = div(@mebibyte, 2)

      texts = [
        {many.("<a>", half) <> many.("</a>", div(half, 3) * 4), true},
        {many.("<a>", @mebibyte), false},
        {"<a>" <> many.("&amp;", @mebibyte) <> "</a>", true},
        {"<a>" <> many.("<![CDATA[", @mebibyte), false},
        {"<a>" <> many.("<!--", @mebibyte), false},
        {"<a>" <> many.("<?a ", @mebibyte), false},
        {"<a " <> many.(" ", @mebibyte) <> "/>", true},
        {"<!DOCTYPE a [" <> many.("%a;", @mebibyte), false},
        {"<!DOCTYPE a [" <> many.("<!ENTITY a \"", @mebibyte), false},
        {many.("<!---->", @mebibyte) <> "<a/>", true}
      ]

      {time, _done} =
        :timer.tc(fn ->
          for {text, read?} <- texts,
              do: assert(Xml.parse(text) != nil == read?, String.slice(text, 0, 20))
        end)

      assert time < 10_000_000
    end

    test "text and a DOCTYPE around the root are refused, comments are not" do
      for text <- [
            "<a/>x",
            "<a></a> x",
            "x<a/>",
            "<a></a><b/>",
            "<a></a><![CDATA[ ]]>",
            "<a></a><!-- open",
            "<a></a><!DOCTYPE a>",
            "<!-- x --><?x?>\n<!DOCTYPE a><a/>",
            "<?x <a/>"
          ],
          do: assert(Xml.parse(text) == nil, text)

      for text <- [" \n<!-- x --><a/><?b?>\n", "<a></a>\n<!-- x --> <?b?>\t"],
          do: assert(%Xml{name: "a"} = Xml.parse(text))
    end

    test "one byte order mark is skipped, and the declared encoding is ignored" do
      assert %Xml{} = Xml.parse("\uFEFF<a/>")
      assert Xml.parse("\uFEFF\uFEFF<a/>") == nil

      for encoding <- ["ISO-8859-1", "utf-16", "invented"],
          do:
            assert(
              %Xml{text: "é"} =
                Xml.parse(~s(<?xml version="1.0" encoding="#{encoding}"?><a>é</a>))
            )
    end

    test "a prefix without a namespace is refused, but xml: is known" do
      for text <- ["<p:a/>", "<a><p:b/></a>", "<a p:b='1'/>"], do: assert(Xml.parse(text) == nil)

      assert %Xml{attributes: %{"b" => "1"}} =
               Xml.parse("<a xml:lang='x' xmlns:p='u' p:b='2' b='1'/>")
    end

    test "a document is of the namespace of the invoices" do
      for name <- ["nfeProc", "resNFe", "procEventoNFe", "resEvento"] do
        type = fn uri -> unzipped(:zlib.gzip(~s(<#{name} xmlns="#{uri}"/>))).type end
        assert type.("x") == :other
        assert type.("http://www.portalfiscal.inf.br/nfe") != :other
      end
    end

    test "no atom is made from a document" do
      parse = fn text -> Xml.parse(text) end

      text = fn mark ->
        Enum.map_join(
          1..500,
          &"<#{mark}#{&1} xmlns:#{mark}x#{&1}='#{mark}u#{&1}' #{mark}a#{&1}='v'/>"
        )
      end

      assert %Xml{} = parse.("<a>#{text.("warm")}</a>")
      before = :erlang.system_info(:atom_count)
      assert %Xml{} = parse.("<a>#{text.("cold")}</a>")
      assert :erlang.system_info(:atom_count) - before < 100
    end
  end

  describe "receivedInvoice.R10" do
    test "a request shows no secret" do
      for fun <- ["listSince", "getByNsu", "getByKey"] do
        shown = inspect(request(fun, %{}), limit: :infinity, printable_limit: :infinity)
        assert shown =~ "Request<"
        assert_no_secret(shown)
      end

      assert inspect(%ListSinceRequest{after_nsu: "7"}) =~ ~s(after_nsu: "7")
    end

    test "no proxy, no file and no log, whatever the environment" do
      folder = Path.join(System.tmp_dir!(), "invented-#{System.unique_integer([:positive])}")
      File.mkdir!(folder)
      proxy = "http://127.0.0.1:1"

      environment =
        for(
          name <- ["HTTPS_PROXY", "HTTP_PROXY", "ALL_PROXY"],
          name <- [name, String.downcase(name)],
          do: {name, proxy}
        ) ++
          [
            {"SSLKEYLOGFILE", folder <> "/keys"},
            {"TMPDIR", folder},
            {"NO_PROXY", ""},
            {"no_proxy", ""}
          ]

      previous = for {name, _value} <- environment, do: {name, System.get_env(name)}

      on_exit(fn ->
        System.put_env(previous)
        File.rm_rf(folder)
      end)

      System.put_env(environment)
      level = Logger.level()
      Logger.configure(level: :debug)
      on_exit(fn -> Logger.configure(level: level) end)
      stranger = issue("Another CA")

      {results, log} =
        with_log(fn ->
          [
            list(serve_reply(@empty)),
            # The two sides of a handshake that fails.
            list(serve_reply(@empty, own: issue("127.0.0.1", issuer: stranger))),
            list(serve_reply(@empty), %{
              "certificatePem" => pem(issue("X", issuer: stranger, key: invented().company.key))
            }),
            list(1)
          ]
        end)

      assert [{:ok, _page} | errors] = results
      for error <- errors, do: assert_error(error, @network)
      assert log == ""
      assert File.ls!(folder) == []
    end

    test "no process shows the key while it waits" do
      parent = self()

      port =
        serve(fn _socket, _request ->
          send(parent, :waiting)
          Process.sleep(:infinity)
        end)

      before = Process.list()
      {:ok, caller} = Task.start(fn -> list(port) end)
      assert_receive :waiting, 5_000
      {:ECPrivateKey, _version, key, _curve, _point, _more} = invented().company.key

      # The caller holds its own request.
      shown =
        for pid <- Process.list() -- [caller | before] do
          items = [:dictionary, :current_stacktrace, :messages, :initial_call]
          [Process.info(pid, items), status(pid)]
        end

      assert length(shown) > 3
      bytes = :erlang.term_to_binary(shown)
      assert :binary.match(bytes, key) == :nomatch
      Process.exit(caller, :kill)
    end

    test "a try that crashes logs no secret" do
      request = request("listSince", %{})

      {_result, [[client, path, {headers, _body}, read]]} =
        traced(fn -> call("listSince", request, []) end)

      {result, log} =
        with_log(fn ->
          client = %{client | base_url: "https://127.0.0.1:1"}
          crash = %{client | accept: fn -> client.tls.() end, tls: fn -> raise "invented" end}
          result = Transport.request(crash, path, {headers, "x"}, read)
          Process.sleep(50)
          result
        end)

      assert_error(result, @network)
      assert log =~ "invented"
      assert_no_secret(log)
      assert_no_secret(inspect(client, limit: :infinity, printable_limit: :infinity))
    end
  end

  # What a process of OTP says of its state, or nil for one that does not answer.
  defp status(pid) do
    :sys.get_status(pid, 200)
  catch
    :exit, _reason -> nil
  end
end
