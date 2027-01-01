ExUnit.start()

defmodule BrasilInterface.Crypto.IcpCertificateTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Crypto.IcpCertificate

  @spec_dir Path.expand("../../../../spec/domains/icpCertificate", __DIR__)

  for file <- ["hostile-chains.json", "hostile-chains-signed.json"],
      hostile = @spec_dir |> Path.join(file) |> File.read!() |> :json.decode(),
      set <- hostile["sets"],
      roots <- [nil, [hostile["root"]]] do
    @now hostile["now"]
    @set set
    @roots roots
    @tag timeout: 2000
    test "hostile CAs end fast: #{set["id"]}, own root #{roots != nil}" do
      assert {:ok, info} =
               IcpCertificate.inspect_certificate(@set["leaf"],
                 intermediates_pem: @set["intermediates"],
                 roots_pem: @roots,
                 now: @now
               )

      assert info.chain_valid == false
      assert info.failure_reason == "unknown_root"
    end
  end

  defp make_chain(not_before, not_after, ku, eku, icp_oid, icp_val) do
    dir = Path.join(System.tmp_dir!(), "ex_icp_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)

    try do
      ca_key = Path.join(dir, "ca.key")
      ca_crt = Path.join(dir, "ca.crt")
      leaf_key = Path.join(dir, "leaf.key")
      leaf_csr = Path.join(dir, "leaf.csr")
      leaf_crt = Path.join(dir, "leaf.crt")
      ext_cfg = Path.join(dir, "ext.cnf")

      {_, 0} =
        System.cmd(
          "openssl",
          [
            "req",
            "-x509",
            "-newkey",
            "rsa:2048",
            "-nodes",
            "-keyout",
            ca_key,
            "-out",
            ca_crt,
            "-subj",
            "/CN=TEST-ONLY ICP-Brasil Root",
            "-not_before",
            "20200101000000Z",
            "-not_after",
            "20350101000000Z"
          ],
          stderr_to_stdout: true
        )

      {_, 0} =
        System.cmd(
          "openssl",
          [
            "req",
            "-newkey",
            "rsa:2048",
            "-nodes",
            "-keyout",
            leaf_key,
            "-out",
            leaf_csr,
            "-subj",
            "/CN=TEST-ONLY Holder"
          ],
          stderr_to_stdout: true
        )

      ext_lines = [
        "keyUsage = critical, #{ku}",
        if(eku, do: "extendedKeyUsage = #{eku}", else: ""),
        if(icp_oid && icp_val,
          do: "subjectAltName = otherName:#{icp_oid};UTF8:#{icp_val}",
          else: ""
        )
      ]

      File.write!(ext_cfg, Enum.join(Enum.reject(ext_lines, &(&1 == "")), "\n") <> "\n")

      {_, 0} =
        System.cmd(
          "openssl",
          [
            "x509",
            "-req",
            "-in",
            leaf_csr,
            "-CA",
            ca_crt,
            "-CAkey",
            ca_key,
            "-CAcreateserial",
            "-out",
            leaf_crt,
            "-extfile",
            ext_cfg,
            "-not_before",
            not_before,
            "-not_after",
            not_after
          ],
          stderr_to_stdout: true
        )

      {File.read!(ca_crt), File.read!(leaf_crt)}
    after
      File.rm_rf!(dir)
    end
  end

  test "valid eCPF certificate" do
    {ca_pem, leaf_pem} =
      make_chain(
        "20250101000000Z",
        "20280101000000Z",
        "digitalSignature",
        "clientAuth",
        "2.16.76.1.3.1",
        "010119901234567890900000000000"
      )

    assert {:ok, info} =
             IcpCertificate.inspect_certificate(leaf_pem,
               roots_pem: [ca_pem],
               now: "2026-06-01",
               purpose: :signing
             )

    assert info.kind == "eCPF"
    assert info.cpf == "12345678909"
    assert info.chain_valid == true
    assert info.status == "chain_ok_revocation_unchecked"
    assert info.revocation == "not_checked"
  end

  test "a root over the PEM limit is handled as a malformed one" do
    {ca_pem, leaf_pem} =
      make_chain("20250101000000Z", "20280101000000Z", "digitalSignature", nil, nil, nil)

    for root <- ["not-a-pem", String.pad_trailing(ca_pem, 65_537, "x")] do
      assert {:ok, %{failure_reason: "invalid_chain"}} =
               IcpCertificate.inspect_certificate(leaf_pem, roots_pem: [root], now: "2026-06-01")
    end
  end

  test "bad cases: expired, unknown root, wrong purpose, malformed" do
    {ca_pem, leaf_pem} =
      make_chain(
        "20250101000000Z",
        "20260101000000Z",
        "digitalSignature",
        nil,
        "2.16.76.1.3.3",
        "12345678000195"
      )

    assert {:ok, expired} =
             IcpCertificate.inspect_certificate(leaf_pem, roots_pem: [ca_pem], now: "2026-06-01")

    assert expired.chain_valid == false
    assert expired.status == "invalid"
    assert expired.failure_reason == "expired"

    assert {:ok, unknown} = IcpCertificate.inspect_certificate(leaf_pem, now: "2025-06-01")
    assert unknown.chain_valid == false
    assert unknown.failure_reason == "unknown_root"

    assert {:ok, wrong} =
             IcpCertificate.inspect_certificate(leaf_pem,
               roots_pem: [ca_pem],
               now: "2025-06-01",
               purpose: :client_auth
             )

    assert wrong.chain_valid == false
    assert wrong.failure_reason == "wrong_purpose"

    assert {:error, %{kind: :invalid_input}} = IcpCertificate.inspect_certificate("not-a-pem")

    assert {:error, %{kind: :invalid_argument}} =
             IcpCertificate.inspect_certificate(leaf_pem, purpose: :bogus)
  end

  test "deep nesting gives invalid_input or a result" do
    doc = @spec_dir |> Path.join("nested.json") |> File.read!() |> :json.decode()

    runs =
      for({id, pem} <- doc["certificates"], do: {id, pem, [doc["ca"]]}) ++
        for {id, pem} <- doc["intermediates"], do: {id, doc["leaf"], [pem, doc["ca"]]}

    for {id, leaf, cas} <- runs do
      opts = [intermediates_pem: cas, roots_pem: [doc["root"]], now: doc["now"]]

      case IcpCertificate.inspect_certificate(leaf, opts) do
        {:ok, _info} -> :ok
        {:error, error} -> assert error.kind == :invalid_input, id
      end
    end
  end

  test "an extension that cannot be read does not pass signing" do
    doc = @spec_dir |> Path.join("signing.json") |> File.read!() |> :json.decode()

    opts = [
      intermediates_pem: [doc["ca"]],
      roots_pem: [doc["root"]],
      now: doc["now"],
      purpose: :signing
    ]

    for {id, pem} <- doc["refused"] do
      case IcpCertificate.inspect_certificate(pem, opts) do
        {:ok, info} -> refute info.chain_valid, id
        {:error, error} -> assert error.kind == :invalid_input, id
      end
    end

    assert {:ok, %{chain_valid: true}} =
             IcpCertificate.inspect_certificate(doc["falseWrittenOut"], opts)
  end

  test "a chain with limits is refused, also one that obeys them" do
    doc = @spec_dir |> Path.join("limited.json") |> File.read!() |> :json.decode()

    for {id, %{"root" => root, "ca" => ca, "leaf" => leaf}} <- doc["chains"] do
      opts = [intermediates_pem: [ca], roots_pem: [root], now: doc["now"]]
      assert {:ok, %{chain_valid: false}} = IcpCertificate.inspect_certificate(leaf, opts), id
    end
  end

  test "malformed certificates give invalid_input or a result" do
    doc = @spec_dir |> Path.join("malformed.json") |> File.read!() |> :json.decode()

    inspect = fn pem ->
      opts = [intermediates_pem: [doc["ca"]], roots_pem: [doc["root"]], now: doc["now"]]

      case IcpCertificate.inspect_certificate(pem, opts) do
        {:error, err} ->
          assert err.kind == :invalid_input
          %{chain_valid: false, cpf: nil}

        {:ok, info} ->
          info
      end
    end

    Enum.each(doc["malformed"], fn {_id, pem} -> inspect.(pem) end)
    refute Enum.any?(doc["refused"], fn {_id, pem} -> inspect.(pem).chain_valid end)
    assert Enum.all?(doc["noHolder"], fn {_id, pem} -> inspect.(pem).cpf == nil end)
  end

  test "the roots of the package pass" do
    for root <- BrasilInterface.Crypto.Roots.default_pem() do
      assert {:ok, %{chain_valid: true}} =
               IcpCertificate.inspect_certificate(root, now: "2026-06-01")
    end
  end

  test "without now, a certificate that expired a minute ago has expired" do
    time = fn minutes ->
      DateTime.utc_now() |> DateTime.add(minutes, :minute) |> Calendar.strftime("%Y%m%d%H%M%SZ")
    end

    for {from, to, reason} <- [{-9, -1, "expired"}, {1, 9, "not_yet_valid"}, {-9, 9, nil}] do
      {ca_pem, leaf_pem} =
        make_chain(time.(from), time.(to), "digitalSignature", nil, nil, nil)

      assert {:ok, %{failure_reason: ^reason}} =
               IcpCertificate.inspect_certificate(leaf_pem, roots_pem: [ca_pem])
    end
  end

  test "limits the size of all intermediates together, before it reads the certificate" do
    at_the_limit = List.duplicate(String.duplicate("x", 65_536), 8)

    assert {:error, %{kind: :invalid_input}} =
             IcpCertificate.inspect_certificate("not-a-pem", intermediates_pem: at_the_limit)

    assert {:error,
            %{kind: :invalid_argument, rule: "icpCertificate.R1", field: "intermediatesPem"}} =
             IcpCertificate.inspect_certificate("not-a-pem",
               intermediates_pem: ["x" | at_the_limit]
             )
  end

  test "refuses an unknown option and one of the wrong type" do
    for {opts, rule, field} <- [
          {[purpos: :signing], "C-OPT-1", "purpos"},
          {[purpos: nil], "C-OPT-1", "purpos"},
          {%{purpose: :signing}, "C-OPT-2", "options"},
          {[intermediates_pem: "one text"], "C-OPT-2", "intermediatesPem"},
          {[roots_pem: [1]], "C-OPT-2", "rootsPem"},
          {[roots_pem: ["text" | "text"]], "C-OPT-2", "rootsPem"},
          {[purpose: false], "icpCertificate.R5", "purpose"},
          {[now: ""], "C-SIG-10", "now"},
          {[now: 20_260_601], "C-SIG-10", "now"}
        ] do
      assert {:error, %{kind: :invalid_argument, rule: ^rule, field: ^field}} =
               IcpCertificate.inspect_certificate("not-a-pem", opts)
    end
  end

  test "an option that is nil is absent" do
    absent = [intermediates_pem: nil, roots_pem: nil, now: nil, purpose: nil]

    for opts <- [nil, absent] do
      assert {:error, %{kind: :invalid_input}} =
               IcpCertificate.inspect_certificate("not-a-pem", opts)
    end
  end
end
