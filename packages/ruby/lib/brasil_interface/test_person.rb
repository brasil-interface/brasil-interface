# frozen_string_literal: true

module BrasilInterface
  # An invented person for tests, from a seed (testPerson.R1 to R11). Test data only: the CPF, the phone and the name can
  # match those of a real person.
  module TestPerson
    # What {from_seed} returns. Every field is invented.
    FakePerson = Data.define(:name, :sex, :birth_date, :mother_name, :cpf, :email, :phone, :street, :number, :neighborhood,
      :city, :municipality_code, :uf, :cep)

    FN = "testPerson.fromSeed"
    MODULUS = 2_147_483_647

    module_function

    # Return an invented person whose fields fit each other. The same seed gives the same person in every language of the
    # library. Raises invalid_input for a seed that is not a whole number from 1 to 2147483646 (testPerson.R1).
    def from_seed(seed)
      raise Error.new(:invalid_input, FN, "testPerson.R1", "#{FN}: seed must be a whole number from 1 to 2147483646") unless seed.is_a?(Integer) && seed.between?(1, MODULUS - 1)

      draw = drawer(seed)
      pick = ->(list) { list[draw.call(list.length)] }
      names = Tables::TEST_PERSON_NAMES
      female = names.fetch("female")
      male = names.fetch("male")
      family = names.fetch("family")
      # The order of the draws is part of the contract (R2).
      sex = draw.call(2).zero? ? "F" : "M"
      first = pick.call((sex == "F") ? female : male)
      i = draw.call(family.length)
      last = family[(i + 1 + draw.call(family.length - 1)) % family.length]
      mother_name = "#{pick.call(female)} #{family[i]}"
      year = 1950 + draw.call(55)
      month = 1 + draw.call(12)
      day = 1 + draw.call(28)
      places = Tables::TEST_PERSON_PLACES
      uf, city, municipality_code, ddd, cep_start, cep_end, region = places.fetch(draw.call(places.length))
      cpf = cpf_of(region, draw)
      phone = "#{ddd}9#{padded(draw.call(100_000_000), 8)}"
      cep_first = cep_start.to_i
      cep = padded(cep_first + draw.call(cep_end.to_i - cep_first + 1), 8)
      FakePerson.new(
        name: "#{first} #{family[i]} #{last}", sex:, birth_date: format("%d-%02d-%02d", year, month, day),
        mother_name:, cpf:, email: "#{first}.#{last}.#{seed}@example.com".downcase, phone:,
        street: "Rua de Teste", number: (1 + draw.call(9999)).to_s, neighborhood: "Bairro de Teste",
        city:, municipality_code:, uf:, cep:
      )
    end

    # The draws of a seed (R2): each call gives the next whole number from 0 to n - 1, after two draws thrown away.
    def drawer(seed)
      state = seed
      step = -> { state = state * 48_271 % MODULUS }
      2.times { step.call }
      ->(n) { step.call % n }
    end

    # A CPF whose ninth digit is the fiscal region of its UF, with the check digits (R7).
    def cpf_of(region, draw)
      first = draw.call(9)
      start = first + ((first >= region.to_i) ? 1 : 0)
      with_check_digit(with_check_digit("#{start}#{padded(draw.call(10_000_000), 7)}#{region}"))
    end

    # The digits with their next check digit, as cpf.R3 and cpf.R4 give it.
    def with_check_digit(digits)
      weights = Array.new(digits.length) { |i| digits.length + 1 - i }
      "#{digits}#{Digits.mod11(Digits.weighted_sum(digits, weights))}"
    end

    def padded(number, length)
      number.to_s.rjust(length, "0")
    end

    private_class_method :drawer, :cpf_of, :with_check_digit, :padded
    private_constant :FN, :MODULUS
  end
end
