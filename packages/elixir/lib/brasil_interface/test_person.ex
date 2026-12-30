# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.TestPerson do
  @moduledoc """
  An invented person for tests, whose fields fit each other (testPerson.R1 to R11).

  The same seed gives the same person in every language of the library. **Test data only**: the name, the CPF and
  the phone can match those of a real person. Never send a message to them or look them up in a register.
  """

  alias BrasilInterface.Data
  alias BrasilInterface.Digits
  alias BrasilInterface.Error

  defmodule FakePerson do
    @moduledoc """
    What `from_seed/1` returns (testPerson.R3 to R10). Every field is invented: `sex` is `"F"` or `"M"`, `birth_date`
    is an ISO date, `cpf` has 11 digits with the right check digits, `phone` is a mobile, and `cep` is 8 digits in a
    range of `uf`, which may not exist.
    """
    defstruct [
      :name,
      :sex,
      :birth_date,
      :mother_name,
      :cpf,
      :email,
      :phone,
      :street,
      :number,
      :neighborhood,
      :city,
      :municipality_code,
      :uf,
      :cep
    ]

    @type t :: %__MODULE__{}
  end

  @modulus 2_147_483_647
  @multiplier 48_271
  # The weights of the CPF check digits (cpf.R3, cpf.R4), as in cpf.ex.
  @w1 [10, 9, 8, 7, 6, 5, 4, 3, 2]
  @w2 [11, 10, 9, 8, 7, 6, 5, 4, 3, 2]

  @doc """
  An invented person from a seed, a whole number from 1 to 2147483646 (testPerson.R1). The same seed gives the same
  person (R2). Any other value, such as text or 1.5, gives `invalid_input`.
  """
  @spec from_seed(term()) :: {:ok, FakePerson.t()} | {:error, Error.t()}
  def from_seed(seed) when is_integer(seed) and seed >= 1 and seed < @modulus do
    {:ok, person(seed)}
  end

  def from_seed(_seed) do
    message = "testPerson.fromSeed: seed must be a whole number from 1 to 2147483646"
    {:error, Error.new(:invalid_input, "testPerson.fromSeed", message, "testPerson.R1")}
  end

  @doc "Like `from_seed/1`, raising on error."
  @spec from_seed!(term()) :: FakePerson.t()
  def from_seed!(seed) do
    seed
    |> from_seed()
    |> Error.unwrap!()
  end

  # One step of the generator (R2): the next state.
  defp step(state), do: rem(state * @multiplier, @modulus)

  # One draw of `n` values: a step, then `state mod n`. The sizes in a list are drawn in order (R2).
  defp draw(n, state) do
    next = step(state)
    {rem(next, n), next}
  end

  defp draws(state, sizes), do: Enum.map_reduce(sizes, state, &draw/2)

  # The draws come in the order of the rules (R2, R4 to R10): `who` takes eight, then `where` takes the rest.
  defp person(seed) do
    {who_fields, state} = who(seed, warm_up(seed))
    struct(FakePerson, Map.merge(who_fields, where(state)))
  end

  # Two steps are thrown away before the first draw (R2).
  defp warm_up(seed) do
    seed
    |> step()
    |> step()
  end

  # The name, sex, birth date and e-mail (R4, R5, R10).
  defp who(seed, state) do
    names = Data.test_person_names()
    female = names["female"]
    family = names["family"]
    family_len = length(family)

    {sex_draw, state1} = draw(2, state)
    sex = if sex_draw == 0, do: "F", else: "M"
    given = if sex == "F", do: female, else: names["male"]

    {[first_draw, i, last_draw, mother_draw, year, month, day], state2} =
      draws(state1, [length(given), family_len, family_len - 1, length(female), 55, 12, 28])

    first = Enum.at(given, first_draw)
    surname = Enum.at(family, i)
    last = Enum.at(family, rem(i + 1 + last_draw, family_len))

    fields = %{
      name: "#{first} #{surname} #{last}",
      sex: sex,
      birth_date: "#{1950 + year}-#{pad(month + 1, 2)}-#{pad(day + 1, 2)}",
      mother_name: "#{Enum.at(female, mother_draw)} #{surname}",
      email: String.downcase("#{first}.#{last}.#{seed}@example.com")
    }

    {fields, state2}
  end

  defp pick_place(state) do
    places = Data.test_person_places()
    {place_draw, next} = draw(length(places), state)
    {Enum.at(places, place_draw), next}
  end

  # The place, CPF, phone, CEP and house number (R6 to R9): the place comes first, then the rest.
  defp where(state) do
    {[uf, city, municipality_code, ddd, cep_start, cep_end, region], next} = pick_place(state)

    first_cep = String.to_integer(cep_start)
    cep_size = String.to_integer(cep_end) - first_cep + 1

    {[region_draw, serial, phone_draw, cep_draw, number], _state} =
      draws(next, [9, 10_000_000, 100_000_000, cep_size, 9999])

    %{
      cpf: cpf_of(region, region_draw, serial),
      phone: ddd <> "9" <> pad(phone_draw, 8),
      street: "Rua de Teste",
      number: Integer.to_string(1 + number),
      neighborhood: "Bairro de Teste",
      city: city,
      municipality_code: municipality_code,
      uf: uf,
      cep: pad(first_cep + cep_draw, 8)
    }
  end

  # The CPF of a fiscal region (R7): the ninth digit is the region, and the first digit is the draw, plus 1 when it
  # reaches the region, so the digits are never all the same.
  defp cpf_of(region, first_draw, serial) do
    fiscal = String.to_integer(region)
    start = if first_draw >= fiscal, do: first_draw + 1, else: first_draw
    base = "#{start}#{pad(serial, 7)}#{region}"
    body = base <> check_digit(base, @w1)
    body <> check_digit(body, @w2)
  end

  # A check digit as text (cpf.R3, cpf.R4).
  defp check_digit(digits, weights) do
    digits
    |> Digits.check_digit(weights)
    |> Integer.to_string()
  end

  defp pad(n, width) do
    n
    |> Integer.to_string()
    |> String.pad_leading(width, "0")
  end
end
