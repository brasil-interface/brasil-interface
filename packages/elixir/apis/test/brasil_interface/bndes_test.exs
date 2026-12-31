defmodule BrasilInterface.BndesTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Bndes
  alias BrasilInterface.Bndes.DatasetSearchQuery
  alias BrasilInterface.Bndes.Parser

  @valid_summary %{
    "id" => "1",
    "name" => "n",
    "title" => "t",
    "notes" => nil,
    "url" => "",
    "organization" => nil,
    "metadata_modified" => nil,
    "num_resources" => 0
  }

  @valid_resource %{
    "id" => "r1",
    "name" => "CSV",
    "format" => "CSV",
    "url" => "",
    "description" => nil,
    "size" => nil,
    "last_modified" => nil
  }

  @valid_dataset %{
    "id" => "1",
    "name" => "n",
    "title" => "t",
    "notes" => "d",
    "url" => "https://example.invalid/ds",
    "organization" => %{"title" => "BNDES"},
    "license_title" => "ODbL",
    "metadata_modified" => "2026-01-01",
    "tags" => [%{"name" => "a"}],
    "resources" => [@valid_resource]
  }

  test "validation errors" do
    assert {:error, %Error{kind: :invalid_argument, field: "query", rule: "bndes.R1"}} =
             Bndes.search_datasets("nope")

    assert {:error, %Error{kind: :invalid_argument, field: "query", rule: "bndes.R1"}} =
             Bndes.search_datasets(%DatasetSearchQuery{query: "   "})

    assert {:error, %Error{kind: :invalid_argument, field: "query", rule: "bndes.R1"}} =
             Bndes.search_datasets(%DatasetSearchQuery{query: String.duplicate("x", 257)})

    assert {:error, %Error{kind: :invalid_argument, field: "page", rule: "bndes.R1"}} =
             Bndes.search_datasets(%DatasetSearchQuery{query: "ok", page: 0})

    assert {:error, %Error{kind: :invalid_argument, field: "query", rule: "bndes.R1"}} =
             Bndes.search_datasets(%DatasetSearchQuery{query: <<255>>})

    assert {:error, %Error{kind: :invalid_input, field: "name", rule: "bndes.R2"}} =
             Bndes.get_dataset(<<255>>)

    assert_raise Error, fn -> Bndes.search_datasets!("nope") end
    assert_raise Error, fn -> Bndes.get_dataset!(<<255>>) end
  end

  test "parser rejects malformed shapes" do
    bad_pages = [
      %{"success" => false, "result" => %{}},
      %{"success" => true, "result" => %{"count" => -1, "results" => []}},
      %{
        "success" => true,
        "result" => %{"count" => 1, "results" => [Map.delete(@valid_summary, "id")]}
      },
      %{
        "success" => true,
        "result" => %{"count" => 1, "results" => [Map.put(@valid_summary, "notes", 123)]}
      },
      %{
        "success" => true,
        "result" => %{"count" => 1, "results" => [Map.put(@valid_summary, "organization", "bad")]}
      }
    ]

    for body <- bad_pages do
      assert_raise Error, fn -> Parser.parse_page("bndes.searchDatasets", body, 0) end
    end

    bad_datasets = [
      %{
        "success" => true,
        "result" =>
          Map.put(@valid_dataset, "resources", [Map.put(@valid_resource, "size", "big")])
      }
    ]

    for body <- bad_datasets do
      assert_raise Error, fn -> Parser.parse_dataset("bndes.getDataset", body) end
    end
  end
end
