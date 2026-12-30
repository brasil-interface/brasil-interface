defmodule BrasilInterface.NfeRejectionTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.NfeRejection
  alias BrasilInterface.Registry

  test "valid? accepts three or four digits, with spaces at any place and at the ends" do
    assert NfeRejection.valid?("100")
    assert NfeRejection.valid?("204")
    assert NfeRejection.valid?("301")
    assert NfeRejection.valid?("1000")
    assert NfeRejection.valid?("1368")
    assert NfeRejection.valid?(" 204 ")
    assert NfeRejection.valid?("2 04")
    assert NfeRejection.valid?(" 10 00 ")
  end

  test "valid? rejects a code not in the table, a wrong length, non-ASCII digits and an empty value" do
    refute NfeRejection.valid?("000")
    refute NfeRejection.valid?("20")
    refute NfeRejection.valid?("2040")
    refute NfeRejection.valid?("20400")
    refute NfeRejection.valid?("20A")
    refute NfeRejection.valid?("")
    refute NfeRejection.valid?("２０４")
    refute NfeRejection.valid?(nil)
  end

  test "get returns the record of a code, and nil for an unknown one" do
    assert NfeRejection.get("100") == %NfeRejection.Info{
             code: "100",
             category: "processing",
             message: "Autorizado o uso da NF-e",
             fix: nil
           }

    assert NfeRejection.get(" 204 ") == %NfeRejection.Info{
             code: "204",
             category: "rejected",
             message: "Rejeição: Duplicidade de NF-e [nRec:999999999999999]",
             fix:
               "Consulte a chave de acesso na SEFAZ; esta numeração e série já foi autorizada anteriormente."
           }

    assert NfeRejection.get("301") == %NfeRejection.Info{
             code: "301",
             category: "denied",
             message: "Uso Denegado: Irregularidade fiscal do emitente",
             fix:
               "Regularize a situação cadastral do emitente junto à SEFAZ da UF antes de emitir novas notas."
           }

    assert NfeRejection.get("1000") == %NfeRejection.Info{
             code: "1000",
             category: "rejected",
             message: "Município do fato gerador do IBS informado indevidamente",
             fix: nil
           }

    assert NfeRejection.get("1368") == %NfeRejection.Info{
             code: "1368",
             category: "rejected",
             message:
               "Código de Crédito Presumido (cCredPres) da Operação não permitido [nItem: 999]",
             fix: nil
           }

    assert NfeRejection.get("000") == nil
    assert NfeRejection.get("") == nil
    assert NfeRejection.get(nil) == nil
  end

  test "registry: nfeRejection.isValid and nfeRejection.get call their domain" do
    checks = [
      {"nfeRejection.isValid", ["100"], NfeRejection.valid?("100")},
      {"nfeRejection.get", ["204"], NfeRejection.get("204")}
    ]

    for {id, args, expected} <- checks do
      assert {:ok, {call, _params, []}} = Registry.fetch(id)
      assert call.(args, []) == expected, id
    end

    assert Registry.fetch("nfeRejection.nope") == :error
  end
end
