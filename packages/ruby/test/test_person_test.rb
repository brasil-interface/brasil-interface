# frozen_string_literal: true

require "test_helper"

class TestPersonTest < Minitest::Test
  FN = "testPerson.fromSeed"
  TP = BrasilInterface::TestPerson

  def test_gives_the_same_person_for_the_same_seed_and_another_for_the_next
    assert_equal TP.from_seed(1), TP.from_seed(1)
    refute_equal TP.from_seed(1), TP.from_seed(2)
  end

  def test_gives_fields_that_fit_each_other
    (1..500).each { |seed| assert_fits(TP.from_seed(seed)) }
  end

  def assert_fits(person)
    assert BrasilInterface::Cpf.valid?(person.cpf)
    assert BrasilInterface::Phone.valid_mobile?(person.phone)
    assert_equal person.uf, BrasilInterface::Cep.get_state(person.cep).uf
    municipality = BrasilInterface::Municipality.get_by_code(person.municipality_code)

    assert_equal [person.city, person.uf], [municipality.name, municipality.uf]
    assert_equal person.name.split(" ")[1], person.mother_name.split(" ")[1]
  end

  def test_refuses_a_seed_that_is_not_a_whole_number_from_1_to_2147483646
    [0, 2_147_483_647, 1.5, Float::NAN, "1", true, nil].each do |seed|
      assert_error(:invalid_input, FN, "testPerson.R1") { TP.from_seed(seed) }
    end
  end
end
