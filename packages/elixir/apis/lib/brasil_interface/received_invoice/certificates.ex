# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.ReceivedInvoice.Certificates do
  @moduledoc false
  # The certificate and the key of the company, from PEM to what :ssl takes, in memory only (receivedInvoice.R2).

  alias BrasilInterface.Apis.Error

  @rule "receivedInvoice.R2"
  @rsa {1, 2, 840, 113_549, 1, 1, 1}
  @rsa_pss {1, 2, 840, 113_549, 1, 1, 10}
  @ec {1, 2, 840, 10_045, 2, 1}
  @keys [:PrivateKeyInfo, :RSAPrivateKey, :ECPrivateKey]
  # Ed25519 and Ed448, which sign a text and not its hash (RFC 8410).
  @edwards [{1, 3, 101, 112}, {1, 3, 101, 113}]

  @typedoc "A key as :ssl takes it: its type and its DER."
  @type key :: {atom(), binary()}

  @doc "The DER of each certificate of a PEM, or invalid_argument on `field` (receivedInvoice.R1, R2)."
  @spec read(String.t(), String.t(), String.t(), term()) ::
          {:ok, [binary()]} | {:error, Error.t()}
  def read(fun, field, rule, pem) do
    ders = for {:Certificate, der, _cipher} <- blocks(pem), do: der

    read? = Enum.all?(ders, &(decoded(&1) != nil))

    if ders != [] and read?,
      do: {:ok, ders},
      else: bad(fun, field, rule, "must be certificates in PEM")
  end

  @doc "The first key of a PEM, not encrypted, or invalid_argument."
  @spec read_key(String.t(), term()) :: {:ok, key()} | {:error, Error.t()}
  def read_key(fun, pem) do
    blocks = blocks(pem)
    first = Enum.find(blocks, fn {type, _der, _cipher} -> type in @keys end)

    with {type, der, :not_encrypted} = block <- first,
         key when key != nil <- attempt(fn -> :public_key.pem_entry_decode(block) end) do
      {:ok, {type, der}}
    else
      _no_key -> bad(fun, "privateKeyPem", @rule, "must be a key in PEM, not encrypted")
    end
  end

  @doc """
  Whether the key is the one of the first certificate. :ssl says nothing about that before the handshake, so the
  key signs a text and the certificate checks it.
  """
  @spec pair(String.t(), [binary()], key()) :: :ok | {:error, Error.t()}
  def pair(fun, [der | _chain], {type, key_der}) do
    case public_key(decoded(der)) do
      nil ->
        bad(fun, "certificatePem", @rule, "has a certificate that the TLS refuses")

      {public, digest} ->
        private = :public_key.pem_entry_decode({type, key_der, :not_encrypted})
        text = "receivedInvoice"

        signed =
          attempt(fn ->
            :public_key.verify(
              text,
              digest,
              :public_key.sign(text, digest, private),
              public
            )
          end)

        if signed, do: :ok, else: bad(fun, "privateKeyPem", @rule, "is not of certificatePem")
    end
  end

  # The public key of a certificate and the hash it signs with, or nil when TLS has no use for it.
  defp public_key({:OTPCertificate, tbs, algorithm, _signature}) do
    {:OTPSubjectPublicKeyInfo, {:PublicKeyAlgorithm, kind, parameters}, key} = elem(tbs, 7)

    cond do
      attempt(fn -> signature(algorithm) end) == nil -> nil
      kind == @rsa -> {key, :sha256}
      kind == @ec -> {{key, parameters}, :sha256}
      kind in @edwards -> {{key, {:namedCurve, kind}}, :none}
      true -> nil
    end
  end

  # :ssl reads how the certificate was signed, and one it does not know ends its process with a crash report.
  defp signature({:SignatureAlgorithm, @rsa_pss, parameters}) do
    {:"RSASSA-PSS-params", _hash, {:MaskGenAlgorithm, _mgf1, {:HashAlgorithm, hash, _none}},
     _salt, _trailer} = parameters

    :public_key.pkix_hash_type(hash)
  end

  defp signature({:SignatureAlgorithm, kind, _parameters}), do: :public_key.pkix_sign_types(kind)

  defp decoded(der), do: attempt(fn -> :public_key.pkix_decode_cert(der, :otp) end)

  # The blocks of a PEM; none when it is not text or a block does not start a line or does not end. The decoder
  # skips such a block, and a chain would go without it. Some editors put a U+FEFF at the start of a text.
  defp blocks(pem) when is_binary(pem) do
    pem = String.replace_prefix(pem, "\uFEFF", "")
    begun = count(pem, ~r/-----BEGIN /)

    if begun == count(pem, ~r/^-----BEGIN /m) and begun == count(pem, ~r/-----END /),
      do: attempt(fn -> :public_key.pem_decode(pem) end) || [],
      else: []
  end

  defp blocks(_other), do: []

  defp count(text, mark), do: length(Regex.scan(mark, text))

  # OTP raises or exits on bad bytes, and its error may quote them: it is dropped (receivedInvoice.R10).
  defp attempt(run) do
    run.()
  catch
    _kind, _reason -> nil
  end

  defp bad(fun, field, rule, what),
    do: {:error, Error.bad_argument(fun, field, rule, "#{fun}: #{field} #{what}")}
end
