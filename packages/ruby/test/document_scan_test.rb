# frozen_string_literal: true

require "test_helper"

class DocumentScanTest < Minitest::Test
  CPF = "17286809725"
  CNPJ = "12.abc.345/01de-35"
  MAX = 1_000_000
  DS = BrasilInterface::DocumentScan

  def test_finds_each_document_with_its_position_in_code_points
    assert_equal [
      DS::DocumentMatch.new(type: "cpf", value: CPF, start: 2, end: 13),
      DS::DocumentMatch.new(type: "cnpj", value: "12ABC34501DE35", start: 16, end: 34)
    ], DS.find("😀 #{CPF}, 😀#{CNPJ}")
  end

  def test_masks_each_document_and_keeps_the_rest
    assert_equal "a ***.868.097-**\n**.***.***/****-** b", DS.mask("a #{CPF}\n#{CNPJ} b")
  end

  def test_goes_on_from_the_next_position_after_a_refused_candidate
    assert_equal 1, DS.find("172.868.097-26.#{CPF}").length
    assert_equal [], DS.find("00000000000000 111.111.111-11")
  end

  def test_refuses_a_cnpj_of_only_zeros_and_a_cpf_that_fails_its_check
    assert_equal [], DS.find("00.000.000/0000-00")
    assert_equal [], DS.find("172.868.097-26")
  end

  def test_finds_a_cnpj_written_in_lower_case
    assert_equal [DS::DocumentMatch.new(type: "cnpj", value: "12ABC34501DE35", start: 0, end: 18)], DS.find(CNPJ)
  end

  def test_masks_a_cpf_without_separators
    assert_equal "***.868.097-**", DS.mask(CPF)
  end

  def test_empty_text_has_no_match
    assert_equal [], DS.find("")
    assert_equal "", DS.mask("")
  end

  def test_refuses_what_is_not_text_with_documentscan_r1
    [nil, 17_286_809_725, "\xFFa"].each do |value|
      assert_error(:invalid_input, "documentScan.find", "documentScan.R1") { DS.find(value) }
      assert_error(:invalid_input, "documentScan.mask", "documentScan.R1") { DS.mask(value) }
    end
  end

  def test_takes_1000000_code_points_and_refuses_one_more
    tail = " #{CPF}"
    text = "😀" * (MAX - tail.length) + tail

    assert_equal [DS::DocumentMatch.new(type: "cpf", value: CPF, start: MAX - 11, end: MAX)], DS.find(text)
    assert_error(:invalid_input, "documentScan.find", "documentScan.R1") { DS.find("#{text} ") }
  end

  def test_answers_fast_on_text_full_of_near_matches
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    assert_equal [], DS.find("172.868.097-26." * 60_000)
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 5
  end
end
