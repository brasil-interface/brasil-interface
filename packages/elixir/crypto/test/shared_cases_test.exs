defmodule BrasilInterface.Crypto.SharedCasesTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Crypto.IcpCertificate

  @cases_path Path.expand("../../../../spec/cases/icpCertificate.json", __DIR__)
  @cases @cases_path |> File.read!() |> :json.decode() |> Map.fetch!("cases")
  @purpose_map %{"any" => :any, "signing" => :signing, "clientAuth" => :client_auth}

  for tc <- @cases do
    @tc tc
    test tc["id"] do
      opts = @tc["options"] || %{}

      kw = [
        intermediates_pem: opts["intermediatesPem"] || [],
        roots_pem: opts["rootsPem"],
        now: opts["now"],
        purpose: Map.get(@purpose_map, opts["purpose"] || "any", :bogus)
      ]

      case @tc["expect"] do
        %{"error" => %{"kind" => kind}} ->
          assert {:error, err} = IcpCertificate.inspect_certificate(hd(@tc["args"]), kw)
          assert Atom.to_string(err.kind) == kind

        %{"returns" => want} ->
          norm = fn
            :null -> nil
            v -> v
          end

          assert {:ok, info} = IcpCertificate.inspect_certificate(hd(@tc["args"]), kw)
          assert info.kind == want["kind"]
          assert info.cpf == norm.(want["cpf"])
          assert info.cnpj == norm.(want["cnpj"])
          assert info.chain_valid == want["chainValid"]
          assert info.revocation == want["revocation"]
          assert info.status == want["status"]
          assert info.purposes == Map.get(want, "purposes", info.purposes)
          # A list holds the reasons the rule allows (icpCertificate.R3).
          assert info.failure_reason in Enum.map(List.wrap(want["failureReason"]), norm)
      end
    end
  end
end
