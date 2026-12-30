# frozen_string_literal: true

require "test_helper"

class NfseDpsTest < Minitest::Test
  DPS = BrasilInterface::NfseDps
  CNPJ_ID = "DPS355030824730000500010100001000000000000001"
  CNPJ_ALNUM_ID = "DPS3550308212ABC34501DE3500001000000000000001"
  CPF_ID = "DPS355030810001234567890900001000000000000001"

  def test_valid_id_accepts_cnpj_alnum_cnpj_cpf_spaces_and_lowercase
    valid = [CNPJ_ID, CNPJ_ALNUM_ID, CPF_ID, "  dps 3550308 212abc34501de35 00001 000000000000001  "]

    valid.each { |value| assert DPS.valid_id?(value) }
  end

  def test_valid_id_rejects_invalid_values
    invalid = [
      "DPS355030811111234567890900001000000000000001",
      "NFS355030824730000500010100001000000000000001",
      "DPS355030834730000500010100001000000000000001",
      "",
      nil,
      "1" * 257
    ]

    invalid.each { |value| refute DPS.valid_id?(value) }
  end

  def test_parse_id_reads_cnpj_and_strips_cpf_prefix
    assert_equal(
      {municipality_code: "3550308", insc_type: "2", insc: "47300005000101", series: "00001", number: "000000000000001"},
      DPS.parse_id(CNPJ_ID).to_h
    )
    assert_equal(
      {municipality_code: "3550308", insc_type: "2", insc: "12ABC34501DE35", series: "00001", number: "000000000000001"},
      DPS.parse_id(CNPJ_ALNUM_ID.downcase).to_h
    )
    assert_equal(
      {municipality_code: "3550308", insc_type: "1", insc: "12345678909", series: "00001", number: "000000000000001"},
      DPS.parse_id(CPF_ID).to_h
    )
  end

  def test_parse_id_raises_r1_for_invalid_input
    assert_error(:invalid_input, "nfseDps.parseId", "nfseDps.R1") { DPS.parse_id("bad") }
    assert_error(:invalid_input, "nfseDps.parseId", "nfseDps.R1") { DPS.parse_id(nil) }
    assert_error(:invalid_input, "nfseDps.parseId", "nfseDps.R1") { DPS.parse_id("1" * 257) }
  end

  def test_build_id_pads_and_normalises_fields
    assert_equal CNPJ_ID, DPS.build_id(input("3550308", "2", "47300005000101", "1", "1"))
    assert_equal CNPJ_ALNUM_ID, DPS.build_id(input("\u00A03550308 ", " 2 ", " 12abc34501de35 ", " 1 ", " 1 "))
    assert_equal CPF_ID, DPS.build_id(input("3550308", "1", "12345678909", "1", "1"))
  end

  def test_build_id_raises_r3_for_invalid_fields
    invalid = [
      input("355030", "2", "47300005000101", "1", "1"),
      input("3550308", "3", "47300005000101", "1", "1"),
      input("3550308", "1", "1234567890A", "1", "1"),
      input("3550308", "1", "1234567890", "1", "1"),
      input("3550308", "2", "4730000500010", "1", "1"),
      input("3550308", "2", "47300005000101", "", "1"),
      input("3550308", "2", "47300005000101", "123456", "1"),
      input("3550308", "2", "47300005000101", "1", "1234567890123456"),
      input(nil, "2", "47300005000101", "1", "1"),
      input("3550308", "2", nil, "1", "1"),
      nil
    ]

    invalid.each { |fields| assert_error(:invalid_input, "nfseDps.buildId", "nfseDps.R3") { DPS.build_id(fields) } }
  end

  private

  def input(municipality_code, insc_type, insc, series, number)
    DPS::NfseDpsIdInput.new(municipality_code:, insc_type:, insc:, series:, number:)
  end
end
