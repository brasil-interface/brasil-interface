defmodule BrasilInterface.Crypto.Error do
  defexception [:kind, :function, :message, :rule, :field]
end

defmodule BrasilInterface.Crypto.IcpCertificate do
  @moduledoc """
  Offline inspection and RFC 5280 path validation for ICP-Brasil X.509 certificates
  using Erlang/OTP `:public_key`.
  """

  alias BrasilInterface.Crypto.Algorithms
  alias BrasilInterface.Crypto.Error
  alias BrasilInterface.Crypto.Roots

  @oid_san {2, 5, 29, 17}
  @oid_ku {2, 5, 29, 15}
  @oid_eku {2, 5, 29, 37}
  @oid_basic_constraints {2, 5, 29, 19}
  @oid_crl_points {2, 5, 29, 31}
  # nameConstraints, policyConstraints and inhibitAnyPolicy.
  @oids_limits [{2, 5, 29, 30}, {2, 5, 29, 36}, {2, 5, 29, 54}]
  @oid_server_auth {1, 3, 6, 1, 5, 5, 7, 3, 1}
  @oid_client_auth {1, 3, 6, 1, 5, 5, 7, 3, 2}
  @oid_icp_cpf {2, 16, 76, 1, 3, 1}
  @oid_icp_cnpj {2, 16, 76, 1, 3, 3}
  @oid_icp_cpf_resp {2, 16, 76, 1, 3, 4}
  # icpCertificate.R1: the longest PEM text that is read.
  @max_pem_chars 65_536
  # icpCertificate.R1: the most intermediates, and the most characters they can have together.
  @max_intermediates 128
  @max_intermediates_chars 524_288

  # icpCertificate.R2: the types a value can have, OCTET STRING, UTF8String, PrintableString and
  # IA5String. Only spaces are dropped around it, and the eight characters before the CPF are
  # printable ASCII, so another character in front never shifts the digits.
  @value_tags [4, 12, 19, 22]
  @cpf_value ~r/\A *[\x21-\x7e][\x20-\x7e]{7}([0-9]{11})/
  @cnpj_value ~r/\A *([0-9A-Za-z]{12}[0-9]{2}) *\z/

  @options [:intermediates_pem, :roots_pem, :now, :purpose]

  def inspect_certificate(cert_pem, opts \\ []) do
    opts = check_options(opts)
    purpose = if opts[:purpose] == nil, do: :any, else: opts[:purpose]

    unless purpose in [:any, :signing, :client_auth] do
      raise Error,
        kind: :invalid_argument,
        function: "icpCertificate.inspect",
        message: "unsupported purpose",
        rule: "icpCertificate.R5",
        field: "purpose"
    end

    now = parse_now(opts[:now])
    intermediates_pem = opts[:intermediates_pem] || []

    if length(intermediates_pem) > @max_intermediates or
         longer_than?(intermediates_pem, @max_intermediates_chars) do
      raise Error,
        kind: :invalid_argument,
        function: "icpCertificate.inspect",
        message: "intermediates_pem too long",
        rule: "icpCertificate.R1",
        field: "intermediatesPem"
    end

    {der, otp_cert, info} = parse_cert(cert_pem, purpose)

    failure_reason =
      precheck(info, now, purpose) ||
        verify_chain(der, otp_cert, intermediates_pem, opts[:roots_pem], now)

    {:ok,
     info
     |> Map.drop([:allowed, :unfit, :not_before, :not_after])
     |> Map.merge(%{
       chain_valid: failure_reason == nil,
       revocation: "not_checked",
       status: if(failure_reason, do: "invalid", else: "chain_ok_revocation_unchecked"),
       failure_reason: failure_reason
     })}
  rescue
    e in Error -> {:error, e}
  end

  # C-OPT-1 and C-OPT-2. A misspelled option would give the answer of another question.
  defp check_options(nil), do: []

  defp check_options(opts) do
    unless Keyword.keyword?(opts),
      do: bad_option("C-OPT-2", "options", "options must be a keyword list")

    for {key, value} <- opts do
      unless key in @options, do: bad_option("C-OPT-1", to_string(key), "unknown option #{key}")

      field = %{intermediates_pem: "intermediatesPem", roots_pem: "rootsPem"}[key]

      if field && not texts?(value),
        do: bad_option("C-OPT-2", field, "#{key} must be a list of PEM texts")
    end

    opts
  end

  defp texts?(nil), do: true

  defp texts?(value),
    do: is_list(value) and not List.improper?(value) and Enum.all?(value, &is_binary/1)

  defp bad_option(rule, field, message) do
    raise Error,
      kind: :invalid_argument,
      function: "icpCertificate.inspect",
      message: message,
      rule: rule,
      field: field
  end

  defp parse_now(nil), do: DateTime.utc_now()

  defp parse_now(given) do
    # Date takes a sign and the year 0000 too.
    case is_binary(given) and given =~ ~r/\A(?!0000)[0-9]{4}-/ and Date.from_iso8601(given) do
      {:ok, d} ->
        DateTime.new!(d, ~T[00:00:00], "Etc/UTC")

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
    if longer_than?([pem], @max_pem_chars),
      do: [],
      else: pem |> first_block() |> :public_key.pem_decode()
  end

  defp first_block(pem) do
    [_, block] = String.split(pem, "-----BEGIN ", parts: 2)
    "CERTIFICATE-----" <> _ = block
    [body, _] = String.split(block, "-----END CERTIFICATE-----", parts: 2)
    false = String.contains?(body, "-----BEGIN ")
    "-----BEGIN " <> body <> "-----END CERTIFICATE-----\n"
  end

  # Bytes are quick to count, and there are never fewer of them than characters.
  defp longer_than?(texts, limit) do
    Enum.sum_by(texts, &byte_size/1) > limit and
      Enum.sum_by(texts, &length(String.codepoints(&1))) > limit
  end

  # OTP raises, throws and exits on malformed fields, and some fail only when they are read.
  defp parse_cert(pem, purpose) do
    {der, otp_cert} = decode_cert(pem)
    unfit = purpose == :signing and ca_or_website?(der, otp_cert)
    {der, otp_cert, Map.put(read_info(otp_cert), :unfit, unfit)}
  catch
    _, _ ->
      raise Error,
        kind: :invalid_input,
        function: "icpCertificate.inspect",
        message: "invalid PEM certificate",
        rule: "icpCertificate.R1"
  end

  defp decode_cert(pem) do
    [{:Certificate, der, :not_encrypted}] = pem_decode(pem)
    # OTP leaves out what follows the certificate in the block.
    {_, ""} = :asn1rt_nif.decode_ber_tlv(der)
    otp_cert = :public_key.pkix_decode_cert(der, :otp)
    ids = for {:Extension, id, _, _} <- extensions(otp_cert), do: id
    # OTP accepts an extension that is there twice.
    true = ids == Enum.uniq(ids)

    # Older versions of OpenSSL take seconds and hundreds of megabytes to read many CRL addresses that are relative to
    # the name of the issuer (CVE-2026-35189). ICP-Brasil uses only full ones (icpCertificate.R1).
    raw = get_ext(otp_cert, @oid_crl_points)
    points = if raw, do: :public_key.der_decode(:CRLDistributionPoints, raw), else: []

    false =
      Enum.any?(points, &match?({:DistributionPoint, {:nameRelativeToCRLIssuer, _}, _, _}, &1))

    {der, otp_cert}
  end

  defp read_info(otp_cert) do
    {kind, cpf, cnpj} = extract_icp_holder(otp_cert)
    {not_before, not_after} = validity_datetimes(otp_cert)

    %{
      kind: kind,
      cpf: cpf,
      cnpj: cnpj,
      serial_number: serial_hex(otp_cert),
      valid_from: not_before |> DateTime.to_date() |> Date.to_iso8601(),
      valid_until: not_after |> DateTime.to_date() |> Date.to_iso8601(),
      purposes: extract_purposes(otp_cert),
      not_before: not_before,
      not_after: not_after,
      allowed: allowed?(otp_cert)
    }
  end

  defp allowed?(otp_cert),
    do: Algorithms.signature_allowed?(otp_cert) and Algorithms.key_allowed?(otp_cert)

  defp precheck(info, now, purpose) do
    cond do
      not info.allowed -> "weak_algorithm"
      not matches_purpose?(info.purposes, purpose) -> "wrong_purpose"
      info.unfit -> "wrong_purpose"
      DateTime.compare(now, info.not_before) == :lt -> "not_yet_valid"
      DateTime.compare(now, info.not_after) == :gt -> "expired"
      true -> nil
    end
  end

  # The reason of the failure, or nil.
  defp verify_chain(leaf_der, otp_cert, intermediates_pem, roots_pem, now) do
    # One that cannot be read raises.
    roots = Enum.map(roots_pem || Roots.default_pem(), &read_cert/1)
    # A CA outside the list of icpCertificate.R3 is left out before the search.
    inters = Enum.filter(read_certs(intermediates_pem), fn {_der, otp} -> allowed?(otp) end)

    # Libraries check the limits of names and policies in different ways, and not all of them, so a
    # chain with one is refused (icpCertificate.R3).
    chains =
      leaf_der
      |> build_chains(otp_cert, inters, [])
      |> Enum.reject(&Enum.any?(&1, fn {_der, otp} -> limited?(otp) end))

    validate_against_roots(roots, chains, now)
  catch
    _, _ -> "invalid_chain"
  end

  defp limited?(otp),
    do: Enum.any?(extensions(otp), fn {:Extension, id, _, _} -> id in @oids_limits end)

  defp read_cert(pem) do
    {_der, otp_cert} = cert = decode_cert(pem)
    _ = read_info(otp_cert)
    cert
  end

  # What cannot be read is left out.
  defp read_certs(pems) do
    Enum.flat_map(pems, fn pem ->
      try do
        [read_cert(pem)]
      catch
        _, _ -> []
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

  # A chain that OTP cannot check does not hide the next one.
  defp path_validation(root_der, chain_ders, verify_fun) do
    :public_key.pkix_path_validation(root_der, chain_ders, verify_fun: verify_fun)
  catch
    _, _ -> :error
  end

  defp validate_against_roots(roots, chains, now) do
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

        case path_validation(root_der, chain_ders, verify_fun) do
          {:ok, _} ->
            all_certs = [{root_der, root_otp} | chain_pairs]

            cond do
              # The others were checked before the search. The signature of the root is not checked.
              not Algorithms.key_allowed?(root_otp) ->
                {:error, :weak}

              Enum.any?(all_certs, fn {_d, o} ->
                DateTime.compare(now, elem(validity_datetimes(o), 1)) == :gt
              end) ->
                {:error, :expired}

              Enum.any?(all_certs, fn {_d, o} ->
                DateTime.compare(now, elem(validity_datetimes(o), 0)) == :lt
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
      :ok in results -> nil
      {:error, :weak} in results -> "weak_algorithm"
      {:error, :expired} in results -> "expired"
      {:error, :not_yet_valid} in results -> "not_yet_valid"
      {:error, :critical_extension} in results -> "invalid_chain"
      true -> "unknown_root"
    end
  end

  defp matches_purpose?(_purposes, :any), do: true

  defp matches_purpose?(purposes, :signing),
    do: "digitalSignature" in purposes or "contentCommitment" in purposes

  defp matches_purpose?(purposes, :client_auth),
    do: "digitalSignature" in purposes and "clientAuth" in purposes

  @signing_types %{
    @oid_ku => :KeyUsage,
    @oid_eku => :ExtKeyUsageSyntax,
    @oid_basic_constraints => :BasicConstraints
  }
  # DER leaves out a cA of FALSE, but some write it.
  @written_false <<48, 3, 1, 1, 0>>

  # Certificates that icpCertificate.R5 keeps out of signing. An extension that cannot be read counts as one: OTP does
  # not tell of data after a value, so what it read is written again and compared.
  defp ca_or_website?(der, otp_cert) do
    plain = extensions(:public_key.pkix_decode_cert(der, :plain))

    [extensions(otp_cert), plain]
    |> Enum.zip()
    |> Enum.any?(fn {{:Extension, oid, _, value}, {:Extension, oid, _, raw}} ->
      type = @signing_types[oid]

      match?({:BasicConstraints, true, _}, value) or
        (oid == @oid_eku and @oid_server_auth in value) or
        (type != nil and raw not in [:public_key.der_encode(type, value), @written_false])
    end)
  end

  defp extensions(cert) do
    case elem(elem(cert, 1), 10) do
      exts when is_list(exts) -> exts
      :asn1_NOVALUE -> []
    end
  end

  defp extract_purposes(otp_cert) do
    ku = get_ext(otp_cert, @oid_ku) || []
    eku = get_ext(otp_cert, @oid_eku) || []

    []
    |> then(&if(:digitalSignature in ku, do: &1 ++ ["digitalSignature"], else: &1))
    |> then(&if(:nonRepudiation in ku, do: &1 ++ ["contentCommitment"], else: &1))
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

  defp validity_datetimes(otp_cert) do
    tbs = elem(otp_cert, 1)
    {:Validity, nb, na} = elem(tbs, 5)
    {parse_asn1_datetime(nb), parse_asn1_datetime(na)}
  end

  defp parse_asn1_datetime({:utcTime, chars}) do
    <<yy::binary-size(2), _::binary>> = text = to_string(chars)
    century = if String.to_integer(yy) >= 50, do: "19", else: "20"
    parse_asn1_datetime({:generalTime, century <> text})
  end

  defp parse_asn1_datetime({:generalTime, chars}) do
    <<year::binary-size(4), month::binary-size(2), day::binary-size(2), hour::binary-size(2),
      min::binary-size(2), sec::binary-size(2), "Z">> = to_string(chars)

    {:ok, datetime, 0} = DateTime.from_iso8601("#{year}-#{month}-#{day}T#{hour}:#{min}:#{sec}Z")
    datetime
  end

  defp serial_hex(otp_cert) do
    tbs = elem(otp_cert, 1)
    Integer.to_string(elem(tbs, 2), 16) |> String.downcase()
  end
end
