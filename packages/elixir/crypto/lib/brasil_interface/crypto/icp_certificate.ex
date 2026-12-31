defmodule BrasilInterface.Crypto.Error do
  defexception [:kind, :function, :message, :rule, :field]
end

defmodule BrasilInterface.Crypto.IcpCertificate do
  @moduledoc """
  Offline inspection and RFC 5280 path validation for ICP-Brasil X.509 certificates
  using Erlang/OTP `:public_key`.
  """

  alias BrasilInterface.Crypto.Error
  alias BrasilInterface.Crypto.Roots

  @oid_san {2, 5, 29, 17}
  @oid_ku {2, 5, 29, 15}
  @oid_eku {2, 5, 29, 37}
  @oid_client_auth {1, 3, 6, 1, 5, 5, 7, 3, 2}
  @oid_icp_cpf {2, 16, 76, 1, 3, 1}
  @oid_icp_cnpj {2, 16, 76, 1, 3, 3}
  @oid_icp_cpf_resp {2, 16, 76, 1, 3, 4}
  @weak_sig_oids [
    {1, 2, 840, 113_549, 1, 1, 2},
    {1, 2, 840, 113_549, 1, 1, 4},
    {1, 2, 840, 113_549, 1, 1, 5},
    {1, 2, 840, 10_040, 4, 3},
    {1, 2, 840, 10_045, 4, 1}
  ]

  # icpCertificate.R1: the longest PEM text that is read.
  @max_pem_chars 65_536
  # icpCertificate.R1: the most characters all intermediates can have together.
  @max_intermediates_chars 524_288

  # icpCertificate.R2: the types a value can have, OCTET STRING, UTF8String, PrintableString and
  # IA5String. Only spaces are dropped around it, and the eight characters before the CPF are
  # printable ASCII, so another character in front never shifts the digits.
  @value_tags [4, 12, 19, 22]
  @cpf_value ~r/\A *[\x21-\x7e][\x20-\x7e]{7}([0-9]{11})/
  @cnpj_value ~r/\A *([0-9A-Za-z]{12}[0-9]{2}) *\z/

  def inspect_certificate(cert_pem, opts \\ []) do
    purpose = Keyword.get(opts, :purpose, :any)

    unless purpose in [:any, :signing, :client_auth] do
      raise Error,
        kind: :invalid_argument,
        function: "icpCertificate.inspect",
        message: "unsupported purpose",
        rule: "icpCertificate.R5",
        field: "purpose"
    end

    now = parse_now(Keyword.get(opts, :now))
    intermediates_pem = Keyword.get(opts, :intermediates_pem, [])

    if longer_than?(intermediates_pem, @max_intermediates_chars) do
      raise Error,
        kind: :invalid_argument,
        function: "icpCertificate.inspect",
        message: "intermediates_pem too long",
        rule: "icpCertificate.R1",
        field: "intermediatesPem"
    end

    {der, otp_cert} = parse_cert(cert_pem)
    {kind, cpf, cnpj} = extract_icp_holder(otp_cert)
    purposes = extract_purposes(otp_cert)
    {not_before, not_after} = validity_dates(otp_cert)

    {chain_valid, failure_reason} =
      verify_chain(
        der,
        otp_cert,
        intermediates_pem,
        Keyword.get(opts, :roots_pem),
        now,
        purpose
      )

    {:ok,
     %{
       kind: kind,
       cpf: cpf,
       cnpj: cnpj,
       serial_number: serial_hex(otp_cert),
       valid_from: Date.to_iso8601(not_before),
       valid_until: Date.to_iso8601(not_after),
       purposes: purposes,
       chain_valid: chain_valid,
       revocation: "not_checked",
       status: if(chain_valid, do: "chain_ok_revocation_unchecked", else: "invalid"),
       failure_reason: failure_reason
     }}
  rescue
    e in Error -> {:error, e}
  end

  defp parse_now(nil), do: Date.utc_today()

  defp parse_now(str) when is_binary(str) do
    case Date.from_iso8601(str) do
      {:ok, d} ->
        d

      _ ->
        raise Error,
          kind: :invalid_argument,
          function: "icpCertificate.inspect",
          message: "now must be YYYY-MM-DD",
          rule: "C-SIG-10",
          field: "now"
    end
  end

  defp pem_decode(pem) do
    if longer_than?([pem], @max_pem_chars), do: [], else: :public_key.pem_decode(pem)
  end

  # Bytes are quick to count, and there are never fewer of them than characters.
  defp longer_than?(texts, limit) do
    Enum.sum_by(texts, &byte_size/1) > limit and
      Enum.sum_by(texts, &length(String.codepoints(&1))) > limit
  end

  defp parse_cert(pem) when is_binary(pem) do
    case pem_decode(pem) do
      [{:Certificate, der, :not_encrypted} | _] ->
        {der, :public_key.pkix_decode_cert(der, :otp)}

      _ ->
        raise Error,
          kind: :invalid_input,
          function: "icpCertificate.inspect",
          message: "invalid PEM certificate",
          rule: "icpCertificate.R1"
    end
  rescue
    _ ->
      raise Error,
        kind: :invalid_input,
        function: "icpCertificate.inspect",
        message: "invalid PEM certificate",
        rule: "icpCertificate.R1"
  end

  defp parse_cert(_) do
    raise Error,
      kind: :invalid_input,
      function: "icpCertificate.inspect",
      message: "invalid PEM certificate",
      rule: "icpCertificate.R1"
  end

  defp verify_chain(leaf_der, otp_cert, intermediates_pem, roots_pem, now, purpose) do
    {not_before, not_after} = validity_dates(otp_cert)

    cond do
      weak_sig?(otp_cert) or weak_rsa?(otp_cert) ->
        {false, "weak_algorithm"}

      not matches_purpose?(otp_cert, purpose) ->
        {false, "wrong_purpose"}

      Date.compare(now, not_before) == :lt ->
        {false, "not_yet_valid"}

      Date.compare(now, not_after) == :gt ->
        {false, "expired"}

      true ->
        roots = parse_optional_ders(roots_pem || Roots.default_pem())
        inters = parse_optional_ders(intermediates_pem)
        chains = build_chains(leaf_der, otp_cert, inters, [])
        validate_against_roots(roots, chains, now)
    end
  rescue
    _ -> {false, "invalid_chain"}
  end

  defp parse_optional_ders(pems) do
    Enum.flat_map(pems, fn pem ->
      try do
        case pem_decode(pem) do
          [{:Certificate, der, :not_encrypted} | _] ->
            [{der, :public_key.pkix_decode_cert(der, :otp)}]

          _ ->
            []
        end
      rescue
        _ -> []
      end
    end)
  end

  # icpCertificate.R3: the most CA certificates allowed between the certificate and the root.
  @max_chain_depth 3
  @max_chains 64

  defp build_chains(cur_der, cur_otp, inters, acc) do
    build_chains(cur_der, cur_otp, inters, acc, 0) |> Enum.take(@max_chains)
  end

  defp build_chains(cur_der, cur_otp, _inters, acc, depth) when depth >= @max_chain_depth do
    [[{cur_der, cur_otp} | acc]]
  end

  defp build_chains(cur_der, cur_otp, inters, acc, depth) do
    issuer = elem(elem(cur_otp, 1), 4)
    subject = elem(elem(cur_otp, 1), 6)
    next_acc = [{cur_der, cur_otp} | acc]

    if issuer == subject do
      [next_acc]
    else
      matches = Enum.filter(inters, fn {_d, o} -> elem(elem(o, 1), 6) == issuer end)

      if matches == [] do
        [next_acc]
      else
        Enum.reduce_while(matches, [], fn {next_der, next_otp} = m, out ->
          found = build_chains(next_der, next_otp, List.delete(inters, m), next_acc, depth + 1)
          combined = out ++ found

          if length(combined) >= @max_chains do
            {:halt, Enum.take(combined, @max_chains)}
          else
            {:cont, combined}
          end
        end)
      end
    end
  end

  defp validate_against_roots(roots, chains, now) do
    now_dt = DateTime.new!(now, ~T[00:00:00], "Etc/UTC")

    verify_fun =
      {fn
         _cert, {:bad_cert, :cert_expired}, state -> {:valid, state}
         _cert, {:bad_cert, _} = reason, _state -> {:fail, reason}
         # OTP leaves extKeyUsage to its caller; the purpose option reads it.
         _cert, {:extension, {:Extension, @oid_eku, _, _}}, state -> {:valid, state}
         _cert, {:extension, _}, state -> {:unknown, state}
         _cert, :valid, state -> {:valid, state}
         _cert, :valid_peer, state -> {:valid, state}
       end, nil}

    results =
      for chain_pairs <- chains, {root_der, root_otp} <- roots do
        # public_key gives no chain back: it checks this one, from this root to the given certificate.
        chain_ders = Enum.map(chain_pairs, &elem(&1, 0))

        case :public_key.pkix_path_validation(root_der, chain_ders, verify_fun: verify_fun) do
          {:ok, _} ->
            all_certs = [{root_der, root_otp} | chain_pairs]

            cond do
              Enum.any?(chain_pairs, fn {_d, o} -> weak_sig?(o) end) or
                  Enum.any?(all_certs, fn {_d, o} -> weak_rsa?(o) end) ->
                {:error, :weak}

              Enum.any?(all_certs, fn {_d, o} ->
                DateTime.compare(now_dt, elem(validity_datetimes(o), 1)) == :gt
              end) ->
                {:error, :expired}

              Enum.any?(all_certs, fn {_d, o} ->
                DateTime.compare(now_dt, elem(validity_datetimes(o), 0)) == :lt
              end) ->
                {:error, :not_yet_valid}

              true ->
                :ok
            end

          {:error, {:bad_cert, :unknown_critical_extension}} ->
            {:error, :critical_extension}

          _ ->
            {:error, :unknown}
        end
      end

    cond do
      :ok in results -> {true, nil}
      {:error, :weak} in results -> {false, "weak_algorithm"}
      {:error, :expired} in results -> {false, "expired"}
      {:error, :not_yet_valid} in results -> {false, "not_yet_valid"}
      {:error, :critical_extension} in results -> {false, "invalid_chain"}
      true -> {false, "unknown_root"}
    end
  end

  defp weak_sig?(otp_cert) do
    elem(elem(otp_cert, 2), 1) in @weak_sig_oids
  end

  defp weak_rsa?(otp_cert) do
    spki = elem(elem(otp_cert, 1), 7)

    case elem(spki, 2) do
      {:RSAPublicKey, modulus, _exp} -> bit_size(:binary.encode_unsigned(modulus)) < 2048
      _ -> false
    end
  end

  defp matches_purpose?(_cert, :any), do: true

  defp matches_purpose?(otp_cert, :signing) do
    ku = get_ext(otp_cert, @oid_ku) || []
    :digitalSignature in ku or :contentCommitment in ku
  end

  defp matches_purpose?(otp_cert, :client_auth) do
    ku = get_ext(otp_cert, @oid_ku) || []
    eku = get_ext(otp_cert, @oid_eku) || []
    :digitalSignature in ku and @oid_client_auth in eku
  end

  defp extract_purposes(otp_cert) do
    ku = get_ext(otp_cert, @oid_ku) || []
    eku = get_ext(otp_cert, @oid_eku) || []

    []
    |> then(&if(:digitalSignature in ku, do: &1 ++ ["digitalSignature"], else: &1))
    |> then(&if(:contentCommitment in ku, do: &1 ++ ["contentCommitment"], else: &1))
    |> then(&if(@oid_client_auth in eku, do: &1 ++ ["clientAuth"], else: &1))
  end

  defp get_ext(otp_cert, oid) do
    tbs = elem(otp_cert, 1)
    exts = elem(tbs, 10)

    if is_list(exts) do
      Enum.find_value(exts, fn {:Extension, e_oid, _crit, val} ->
        if e_oid == oid, do: val
      end)
    end
  end

  defp extract_icp_holder(otp_cert) do
    san = get_ext(otp_cert, @oid_san) || []

    found =
      Enum.reduce(san, %{}, fn
        {:otherName, {_tag, oid, raw}}, acc when oid in [@oid_icp_cpf, @oid_icp_cpf_resp] ->
          put_match(acc, oid, Regex.run(@cpf_value, string_value(raw)))

        {:otherName, {_tag, @oid_icp_cnpj, raw}}, acc ->
          put_match(acc, @oid_icp_cnpj, Regex.run(@cnpj_value, string_value(raw)))

        _, acc ->
          acc
      end)

    cpf = found[@oid_icp_cpf] || found[@oid_icp_cpf_resp]
    cnpj = found[@oid_icp_cnpj]

    cond do
      cnpj != nil -> {"eCNPJ", cpf, cnpj}
      cpf != nil -> {"eCPF", cpf, nil}
      true -> {"other", nil, nil}
    end
  end

  defp put_match(found, _oid, nil), do: found
  defp put_match(found, oid, [_, value]), do: Map.put(found, oid, String.upcase(value, :ascii))

  # The content of a DER value, or "" for a type R2 does not allow. A constructed value is a list.
  defp string_value({:asn1_OPENTYPE, der}), do: string_value(der)

  defp string_value(der) when is_binary(der) do
    case :asn1rt_nif.decode_ber_tlv(der) do
      {{tag, value}, _rest} when tag in @value_tags and is_binary(value) -> value
      _ -> ""
    end
  end

  defp string_value(_), do: ""

  defp validity_dates(otp_cert) do
    {nb, na} = validity_datetimes(otp_cert)
    {DateTime.to_date(nb), DateTime.to_date(na)}
  end

  defp validity_datetimes(otp_cert) do
    tbs = elem(otp_cert, 1)
    {:Validity, nb, na} = elem(tbs, 5)
    {parse_asn1_datetime(nb), parse_asn1_datetime(na)}
  end

  defp parse_asn1_datetime({:utcTime, chars}) do
    s = to_string(chars)
    yy = String.to_integer(String.slice(s, 0, 2))
    year = if yy >= 50, do: 1900 + yy, else: 2000 + yy
    month = String.to_integer(String.slice(s, 2, 2))
    day = String.to_integer(String.slice(s, 4, 2))
    hour = String.to_integer(String.slice(s, 6, 2))
    min = String.to_integer(String.slice(s, 8, 2))
    sec = String.to_integer(String.slice(s, 10, 2))
    DateTime.new!(Date.new!(year, month, day), Time.new!(hour, min, sec), "Etc/UTC")
  end

  defp parse_asn1_datetime({:generalTime, chars}) do
    s = to_string(chars)
    year = String.to_integer(String.slice(s, 0, 4))
    month = String.to_integer(String.slice(s, 4, 2))
    day = String.to_integer(String.slice(s, 6, 2))
    hour = String.to_integer(String.slice(s, 8, 2))
    min = String.to_integer(String.slice(s, 10, 2))
    sec = String.to_integer(String.slice(s, 12, 2))
    DateTime.new!(Date.new!(year, month, day), Time.new!(hour, min, sec), "Etc/UTC")
  end

  defp serial_hex(otp_cert) do
    tbs = elem(otp_cert, 1)
    Integer.to_string(elem(tbs, 2), 16) |> String.downcase()
  end
end
