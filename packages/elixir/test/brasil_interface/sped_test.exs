defmodule BrasilInterface.SpedTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Error
  alias BrasilInterface.Registry
  alias BrasilInterface.Sped
  alias BrasilInterface.Sped.CheckResult
  alias BrasilInterface.Sped.Issue

  @valid_file Enum.join(
                [
                  "|0000|018|0|01062026|30062026|EMPRESA EXEMPLO|",
                  "|9900|0000|1|",
                  "|9900|9900|4|",
                  "|9900|9990|1|",
                  "|9900|9999|1|",
                  "|9990|6|",
                  "|9999|7|",
                  ""
                ],
                "\n"
              )

  test "accepts a valid SPED file with LF or CRLF and optional trailing newline" do
    expected = {:ok, %CheckResult{valid: true, line_count: 7, issues: []}}
    crlf = String.replace(@valid_file, "\n", "\r\n")
    no_trailing = String.trim_trailing(@valid_file, "\n")

    assert Sped.check_structure(@valid_file) == expected
    assert Sped.check_structure(crlf) == expected
    assert Sped.check_structure(no_trailing) == expected
  end

  test "ignores non-validated registers inside the envelope" do
    content =
      Enum.join(
        [
          "|0000|018|0|01062026|30062026|EMPRESA|",
          "|0001|0|",
          "|9900|0000|1|",
          "|9900|0001|1|",
          "|9900|9900|5|",
          "|9900|9990|1|",
          "|9900|9999|1|",
          "|9990|7|",
          "|9999|9|"
        ],
        "\n"
      )

    assert Sped.check_structure(content) ==
             {:ok, %CheckResult{valid: true, line_count: 9, issues: []}}
  end

  test "reports framing and register issues in line order" do
    content = Enum.join(["bad line", "|", "|abc1|data|", "|0000|018|0|01062026|30062026|"], "\n")

    assert {:ok, %CheckResult{valid: false, line_count: 4, issues: issues}} =
             Sped.check_structure(content)

    assert issues == [
             %Issue{
               line: 1,
               register: "",
               code: "bad_framing",
               message: "line must start and end with '|'"
             },
             %Issue{
               line: 2,
               register: "",
               code: "bad_framing",
               message: "line must start and end with '|'"
             },
             %Issue{
               line: 3,
               register: "abc1",
               code: "bad_register",
               message: "invalid register code: abc1"
             },
             %Issue{
               line: 1,
               register: "0000",
               code: "missing_opening",
               message: "first line must be register 0000"
             },
             %Issue{
               line: 4,
               register: "0000",
               code: "missing_closing",
               message: "last line must be register 9999"
             }
           ]
  end

  test "reports missing opening and closing when no valid lines exist" do
    assert {:ok, %CheckResult{valid: false, line_count: 1, issues: issues}} =
             Sped.check_structure("not pipe delimited")

    assert issues == [
             %Issue{
               line: 1,
               register: "",
               code: "bad_framing",
               message: "line must start and end with '|'"
             },
             %Issue{
               line: 1,
               register: "",
               code: "missing_opening",
               message: "first line must be register 0000"
             },
             %Issue{
               line: 1,
               register: "",
               code: "missing_closing",
               message: "last line must be register 9999"
             }
           ]
  end

  test "reports register, block 9, and line count mismatches including non-numeric counts" do
    content =
      Enum.join(
        [
          "|0000|018|0|01062026|30062026|EMPRESA|",
          "|9900|0000|x|",
          "|9900|9900|1|",
          "|9990|9|",
          "|9999|abc|"
        ],
        "\n"
      )

    assert {:ok, %CheckResult{valid: false, line_count: 5, issues: issues}} =
             Sped.check_structure(content)

    assert issues == [
             %Issue{
               line: 2,
               register: "9900",
               code: "register_count_mismatch",
               message: "register 0000 count mismatch: declared x, actual 1"
             },
             %Issue{
               line: 3,
               register: "9900",
               code: "register_count_mismatch",
               message: "register 9900 count mismatch: declared 1, actual 2"
             },
             %Issue{
               line: 4,
               register: "9990",
               code: "block9_count_mismatch",
               message: "block 9 count mismatch: declared 9, actual 4"
             },
             %Issue{
               line: 5,
               register: "9999",
               code: "line_count_mismatch",
               message: "line count mismatch: declared abc, actual 5"
             },
             %Issue{
               line: 0,
               register: "9990",
               code: "missing_register_count",
               message: "missing 9900 count for register 9990"
             },
             %Issue{
               line: 0,
               register: "9999",
               code: "missing_register_count",
               message: "missing 9900 count for register 9999"
             }
           ]
  end

  test "checks x990 block closers and duplicate/missing 9900 entries" do
    content =
      Enum.join(
        [
          "|0000|018|0|01062026|30062026|EMPRESA|",
          "|0990|5|",
          "|C990|1|",
          "|9900|0000|1|",
          "|9900|0000|1|",
          "|9900|0990|1|",
          "|9900|9900|5|",
          "|9900|C990|1|",
          "|9999|9|"
        ],
        "\n"
      )

    assert {:ok, %CheckResult{valid: false, line_count: 9, issues: issues}} =
             Sped.check_structure(content)

    assert issues == [
             %Issue{
               line: 2,
               register: "0990",
               code: "block_count_mismatch",
               message: "block 0 count mismatch: declared 5, actual 2"
             },
             %Issue{
               line: 5,
               register: "9900",
               code: "duplicate_register_count",
               message: "duplicate 9900 count for register 0000"
             },
             %Issue{
               line: 0,
               register: "9999",
               code: "missing_register_count",
               message: "missing 9900 count for register 9999"
             }
           ]
  end

  test "validates DT_INI and DT_FIN dates including leap years and year zero" do
    reversed = "|0000|018|0|30062026|01062026|EMPRESA|\n|9999|2|"

    assert {:ok, %CheckResult{issues: [%Issue{code: "invalid_date_range", message: msg1}]}} =
             Sped.check_structure(reversed)

    assert msg1 == "DT_INI is after DT_FIN"

    for invalid <- [
          "|0000|018|0|29022025|01032025|EMPRESA|\n|9999|2|",
          "|0000|018|0|01010000|01012026|EMPRESA|\n|9999|2|",
          "|0000|018|0|31042026|01052026|EMPRESA|\n|9999|2|"
        ] do
      assert {:ok, %CheckResult{issues: [%Issue{code: "invalid_date_range", message: msg2}]}} =
               Sped.check_structure(invalid)

      assert msg2 == "invalid DT_INI or DT_FIN date"
    end

    leap = "|0000|018|0|29022024|01032024|EMPRESA|\n|9999|2|"

    assert Sped.check_structure(leap) ==
             {:ok, %CheckResult{valid: true, line_count: 2, issues: []}}

    missing_dates = "|0000|018|0|||\n|9999|2|"

    assert Sped.check_structure(missing_dates) ==
             {:ok, %CheckResult{valid: true, line_count: 2, issues: []}}
  end

  test "refuses empty, whitespace-only, non-string, and invalid UTF-8 inputs with sped.R1" do
    for value <- ["", "   \n\t", nil, 123, <<0xFF>>] do
      assert {:error,
              %Error{kind: :invalid_input, function: "sped.checkStructure", rule: "sped.R1"}} =
               Sped.check_structure(value)
    end
  end

  test "check_structure!/1 returns the result and raises on invalid input" do
    assert %CheckResult{valid: true, line_count: 7, issues: []} =
             Sped.check_structure!(@valid_file)

    assert_raise Error, fn -> Sped.check_structure!("") end
  end

  test "registry: sped.checkStructure calls Sped.check_structure/1" do
    assert {:ok, {call, 1, []}} = Registry.fetch("sped.checkStructure")
    assert call.([@valid_file], []) == Sped.check_structure(@valid_file)
  end
end
