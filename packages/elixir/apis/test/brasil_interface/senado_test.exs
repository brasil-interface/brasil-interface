defmodule BrasilInterface.SenadoTest do
  # Refusals before any request and malformed record shapes. Default hosts are in default_host_test.exs.
  use ExUnit.Case, async: true

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Http
  alias BrasilInterface.Senado
  alias BrasilInterface.Senado.Matter
  alias BrasilInterface.Senado.Senator

  test "every raising twin raises the error of its function" do
    assert_raise Error, fn -> Senado.list_senators!(nope: 1) end
    assert_raise Error, fn -> Senado.get_senator!(0, []) end
    assert_raise Error, fn -> Senado.get_matter!(0, []) end
    assert_raise Error, fn -> Senado.get_senator!(0) end
    assert_raise Error, fn -> Senado.get_matter!(0) end
  end

  test "a code outside 1 to 2^53 - 1 is invalid_argument before any request" do
    assert {:error, %Error{kind: :invalid_argument, field: "code", rule: "senado.R1"}} =
             Senado.get_senator(0)

    assert {:error, %Error{kind: :invalid_argument, field: "code", rule: "senado.R1"}} =
             Senado.get_matter(0)
  end

  test "non-string required and optional fields are upstream" do
    bad_senator = %{
      "IdentificacaoParlamentar" => %{
        "CodigoParlamentar" => "5672",
        "NomeParlamentar" => "Alan Rick",
        "NomeCompletoParlamentar" => "Alan Rick Miranda",
        "SexoParlamentar" => "Masculino",
        "UfParlamentar" => "AC",
        "EmailParlamentar" => 123
      }
    }

    assert {:error, %Error{kind: :upstream}} =
             Http.shaped("senado.getSenator", fn ->
               Senator.read("senado.getSenator", bad_senator)
             end)

    bad_req_matter = %{
      "IdentificacaoMateria" => %{
        "CodigoMateria" => 123,
        "DescricaoIdentificacaoMateria" => "PL 1/2026",
        "SiglaSubtipoMateria" => "PL",
        "DescricaoSubtipoMateria" => "Projeto de Lei",
        "NumeroMateria" => "1",
        "AnoMateria" => "2026",
        "IndicadorTramitando" => "Sim"
      }
    }

    assert {:error, %Error{kind: :upstream}} =
             Http.shaped("senado.getMatter", fn ->
               Matter.read("senado.getMatter", bad_req_matter)
             end)

    bad_opt_matter = %{
      "IdentificacaoMateria" => %{
        "CodigoMateria" => "1",
        "DescricaoIdentificacaoMateria" => "PL 1/2026",
        "SiglaSubtipoMateria" => "PL",
        "DescricaoSubtipoMateria" => "Projeto de Lei",
        "NumeroMateria" => "1",
        "AnoMateria" => "2026",
        "IndicadorTramitando" => "Não"
      },
      "DadosBasicosMateria" => %{"EmentaMateria" => 123}
    }

    assert {:error, %Error{kind: :upstream}} =
             Http.shaped("senado.getMatter", fn ->
               Matter.read("senado.getMatter", bad_opt_matter)
             end)
  end
end
