defmodule BrasilInterface.Crypto.Algorithms do
  @moduledoc false
  # The signature algorithms and keys a certificate chain may use (icpCertificate.R3), read from the
  # record of OTP. It is a list of what passes, because one algorithm has many names.

  @rsa {1, 2, 840, 113_549, 1, 1, 1}
  @rsa_pss {1, 2, 840, 113_549, 1, 1, 10}
  @mgf1 {1, 2, 840, 113_549, 1, 1, 8}
  @ec {1, 2, 840, 10_045, 2, 1}
  # SHA-256, SHA-384 and SHA-512, with RSA PKCS #1 v1.5 and with ECDSA.
  @signatures [
    {1, 2, 840, 113_549, 1, 1, 11},
    {1, 2, 840, 113_549, 1, 1, 12},
    {1, 2, 840, 113_549, 1, 1, 13},
    {1, 2, 840, 10_045, 4, 3, 2},
    {1, 2, 840, 10_045, 4, 3, 3},
    {1, 2, 840, 10_045, 4, 3, 4}
  ]
  @hashes [
    {2, 16, 840, 1, 101, 3, 4, 2, 1},
    {2, 16, 840, 1, 101, 3, 4, 2, 2},
    {2, 16, 840, 1, 101, 3, 4, 2, 3}
  ]
  # 2,048 to 8,192 bits.
  @modulus_from 2 ** 2047
  @modulus_to 2 ** 8192 - 1
  @curves [{1, 2, 840, 10_045, 3, 1, 7}, {1, 3, 132, 0, 34}, {1, 3, 132, 0, 35}]

  # Fails to match when the certificate names two signature algorithms.
  def signature_allowed?({:OTPCertificate, tbs, algorithm, _signature}) do
    ^algorithm = elem(tbs, 3)
    signature?(algorithm)
  end

  def key_allowed?({:OTPCertificate, tbs, _algorithm, _signature}) do
    {:OTPSubjectPublicKeyInfo, {:PublicKeyAlgorithm, oid, params}, key} = elem(tbs, 7)
    key?(oid, params, key)
  end

  defp signature?(
         {:SignatureAlgorithm, @rsa_pss,
          {:"RSASSA-PSS-params", {:HashAlgorithm, hash, _},
           {:MaskGenAlgorithm, @mgf1, {:HashAlgorithm, mask_hash, _}}, _salt, _trailer}}
       ),
       do: hash in @hashes and mask_hash in @hashes

  defp signature?({:SignatureAlgorithm, oid, _params}), do: oid in @signatures

  defp key?(oid, _params, {:RSAPublicKey, modulus, exponent}) when oid in [@rsa, @rsa_pss] do
    modulus in @modulus_from..@modulus_to and exponent in 3..4_294_967_295 and
      rem(exponent, 2) == 1
  end

  defp key?(@ec, {:namedCurve, curve}, _point), do: curve in @curves
  defp key?(_oid, _params, _key), do: false
end
