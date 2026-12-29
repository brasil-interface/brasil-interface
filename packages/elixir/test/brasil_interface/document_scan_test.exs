defmodule BrasilInterface.DocumentScanTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.DocumentScan
  alias BrasilInterface.DocumentScan.Match
  alias BrasilInterface.Error
  alias BrasilInterface.Registry

  @cpf "17286809725"
  @cnpj "12.abc.345/01de-35"
  @max 1_000_000

  test "finds each document with its position in code points" do
    assert DocumentScan.find("😀 #{@cpf}, 😀#{@cnpj}") ==
             {:ok,
              [
                %Match{type: "cpf", value: @cpf, start: 2, end: 13},
                %Match{type: "cnpj", value: "12ABC34501DE35", start: 16, end: 34}
              ]}
  end

  test "masks each document and keeps the rest" do
    assert DocumentScan.mask("a #{@cpf}\n#{@cnpj} b") ==
             {:ok, "a ***.868.097-**\n**.***.***/****-** b"}
  end

  test "goes on from the next position after a refused candidate" do
    assert {:ok, [%Match{value: @cpf}]} = DocumentScan.find("172.868.097-26.#{@cpf}")
    assert DocumentScan.find("00000000000000 111.111.111-11") == {:ok, []}
  end

  test "empty text has no match and masks to itself" do
    assert DocumentScan.find("") == {:ok, []}
    assert DocumentScan.mask("") == {:ok, ""}
  end

  test "refuses what is not text with documentScan.R1" do
    for value <- [nil, 17_286_809_725, <<0xED, 0xA0, 0x80, ?a>>, <<0xFF>>] do
      for {name, fun} <- [find: &DocumentScan.find/1, mask: &DocumentScan.mask/1] do
        function = "documentScan.#{name}"

        assert {:error,
                %Error{kind: :invalid_input, function: ^function, rule: "documentScan.R1"}} =
                 fun.(value)
      end
    end
  end

  test "takes 1,000,000 code points and refuses one more" do
    tail = " #{@cpf}"
    text = String.duplicate("😀", @max - String.length(tail)) <> tail

    assert {:ok, [%Match{end: @max}]} = DocumentScan.find(text)

    assert {:error, %Error{rule: "documentScan.R1"}} = DocumentScan.find(text <> " ")
    assert {:error, %Error{rule: "documentScan.R1"}} = DocumentScan.mask(text <> " ")
  end

  test "finds nothing in a long text of near matches" do
    text = String.duplicate("172.868.097-26.", 60_000)
    assert DocumentScan.find(text) == {:ok, []}
  end

  test "the ! functions return the value alone, and raise the error" do
    assert [%DocumentScan.Match{type: "cpf"}] = DocumentScan.find!(@cpf)
    assert DocumentScan.mask!("sem documento") == "sem documento"
    assert_raise Error, fn -> DocumentScan.find!(nil) end
    assert_raise Error, fn -> DocumentScan.mask!(nil) end
  end

  test "registry: documentScan.find and documentScan.mask call their functions" do
    text = "cpf #{@cpf}"

    assert {:ok, {find, 1, []}} = Registry.fetch("documentScan.find")
    assert find.([text], []) == DocumentScan.find(text)

    assert {:ok, {mask, 1, []}} = Registry.fetch("documentScan.mask")
    assert mask.([text], []) == DocumentScan.mask(text)
  end
end
