defmodule BrasilInterface.TestPersonTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Cep
  alias BrasilInterface.Cpf
  alias BrasilInterface.Error
  alias BrasilInterface.Municipality
  alias BrasilInterface.Phone
  alias BrasilInterface.TestPerson

  test "gives the same person for the same seed, and another for the next" do
    assert TestPerson.from_seed(1) == TestPerson.from_seed(1)
    refute TestPerson.from_seed(1) == TestPerson.from_seed(2)
  end

  test "gives fields that fit each other" do
    for seed <- 1..500 do
      {:ok, person} = TestPerson.from_seed(seed)
      assert Cpf.valid?(person.cpf)
      assert Phone.valid_mobile?(person.phone)
      assert {:ok, %{uf: uf}} = Cep.get_state(person.cep)
      assert uf == person.uf
      assert %{name: city, uf: ^uf} = Municipality.get_by_code(person.municipality_code)
      assert city == person.city

      [_first, surname, _last] = String.split(person.name, " ")
      [_mother_first, mother_surname] = String.split(person.mother_name, " ")
      assert surname == mother_surname
    end
  end

  test "refuses a seed that is not a whole number from 1 to 2147483646" do
    for seed <- [0, 2_147_483_647, 1.5, nil, true, "1"] do
      assert {:error, %Error{kind: :invalid_input, rule: "testPerson.R1"}} =
               TestPerson.from_seed(seed)
    end
  end

  test "from_seed! gives the person, or raises the error" do
    assert %TestPerson.FakePerson{uf: "AC"} = TestPerson.from_seed!(1)
    assert_raise Error, fn -> TestPerson.from_seed!(0) end
  end
end
