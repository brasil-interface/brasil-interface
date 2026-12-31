# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.ReceivedInvoiceChainTest do
  # What the server gets of the company's chain, by key, TLS version and the authorities that it names. OTP orders
  # the entries of `certs_keys` by the kind of the key, so each kind is here.
  use ExUnit.Case, async: true

  import BrasilInterface.Apis.ReceivedInvoiceServer

  alias BrasilInterface.Apis.Error

  @keys [rsa: {:rsa, 2048}, p256: {:ec, :secp256r1}, p384: {:ec, :secp384r1}]

  for {name, key} <- @keys,
      version <- [:"tlsv1.2", :"tlsv1.3"],
      named <- [:none, :root, :middle, :others] do
    # In TLS 1.3 OTP sends no chain that the server does not name, only a certificate alone.
    wanted = if {version, named} == {:"tlsv1.3", :others}, do: :certificate, else: :chain

    @key key
    @version version
    @named named
    @wanted wanted
    test "#{name}, #{version}, a server that names #{named}: the #{wanted} arrives" do
      assert arrived(@key, @version, @named) == @wanted
    end
  end

  # The server trusts the root only, so it takes the certificate only when the one of the middle came with it.
  defp arrived({kind, size}, version, named) do
    %{middle: middle} = invented()
    own = issue(company(), issuer: middle, key: new_key(kind, size))
    test = self()

    port =
      serve_reply(
        %{"text" => "empty"},
        [versions: [version], partial_chain: &trusted/1, verify_fun: {&seen/3, test}] ++
          names(named)
      )

    change = %{"certificatePem" => pem(own) <> pem(middle), "privateKeyPem" => key_pem(own)}

    case list(port, change) do
      {:ok, _page} -> :chain
      {:error, %Error{kind: :network}} -> if seen?(), do: :certificate, else: :nothing
    end
  end

  defp new_key(:rsa, bits), do: rsa(bits)
  defp new_key(:ec, curve), do: ec(curve)

  # OTP names the authorities that it trusts. These have the same names and other keys: they are named, and
  # `trusted/1` is what decides.
  defp names(:none), do: [certificate_authorities: false]
  defp names(:root), do: [cacerts: [issue(invented().root.name).der]]
  defp names(:middle), do: [cacerts: [issue(invented().middle.name).der]]
  defp names(:others), do: [cacerts: [issue("Another CA").der]]

  defp trusted(chain) do
    %{root: root, middle: middle} = invented()
    assert :public_key.pkix_is_issuer(middle.der, root.der)
    if middle.der in chain, do: {:trusted_ca, middle.der}, else: :unknown_ca
  end

  defp seen(_certificate, event, test) do
    send(test, :seen)

    case event do
      {:bad_cert, reason} -> {:fail, reason}
      {:extension, _extension} -> {:unknown, test}
      _valid -> {:valid, test}
    end
  end

  defp seen? do
    receive do
      :seen -> true
    after
      0 -> false
    end
  end
end
