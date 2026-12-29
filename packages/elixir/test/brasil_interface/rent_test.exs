defmodule BrasilInterface.RentTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Error
  alias BrasilInterface.Rent

  @flat List.duplicate("0.00", 12)

  test "multiplies the monthly changes and rounds half up" do
    assert Rent.adjust("1000.00", List.duplicate("1", 12)) ==
             {:ok, %Rent.Adjustment{amount: "1126.83", factor: "1.12682503"}}

    assert {:ok, %Rent.Adjustment{amount: "1.01"}} = Rent.adjust("1.00", ["0.5" | tl(@flat)])
  end

  test "lowers the rent when the index falls" do
    assert {:ok, %Rent.Adjustment{amount: "900.00"}} = Rent.adjust("1000.00", ["-10" | tl(@flat)])
  end

  test "checks the changes, then the amount, then the limit" do
    assert {:error, %Error{rule: "rent.R2"}} = Rent.adjust("x", ["x"])
    assert {:error, %Error{rule: "rent.R2"}} = Rent.adjust("x", nil)
    assert {:error, %Error{rule: "rent.R3"}} = Rent.adjust("x", [])
    assert {:error, %Error{rule: "rent.R1"}} = Rent.adjust("x", @flat)

    for {amount, rate} <- [{"1000000000000.00", "-50"}, {"999999999999.99", "0.01"}] do
      assert {:error, %Error{kind: :out_of_range, rule: "rent.R8"}} =
               Rent.adjust(amount, [rate | tl(@flat)])
    end
  end

  test "adjust! gives the adjustment, or raises the error" do
    assert %Rent.Adjustment{amount: "1000.00"} = Rent.adjust!("1000.00", @flat)
    assert_raise Error, fn -> Rent.adjust!("x", @flat) end
  end
end
