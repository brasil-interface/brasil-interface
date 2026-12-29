# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.PixCharge do
  @moduledoc """
  The JSON body of a Pix charge for the Pix API (pixCharge.R1 to R19). The builders check the fields and send nothing: the
  address, the certificate and the credentials come from the contract with the PSP.

  `build_immediate/1` is `PUT /cob/{txid}` or `POST /cob`, `build_due/1` is `PUT /cobv/{txid}`. Amounts are text such as
  `"37.00"`, and dates are ISO strings (C-SIG-10).
  """

  alias BrasilInterface.Error
  alias BrasilInterface.Normalise
  alias BrasilInterface.PixCharge.Body
  alias BrasilInterface.PixCharge.PaymentDate

  defmodule ImmediateChargeInput do
    @moduledoc "The fields of an immediate charge (pixCharge.buildImmediate), all text (pixCharge.R3)."
    defstruct [:receiver, :amount, :payer_tax_id, :payer_name, :expiration, :message]

    @type t :: %__MODULE__{
            receiver: String.t() | nil,
            amount: String.t() | nil,
            payer_tax_id: String.t() | nil,
            payer_name: String.t() | nil,
            expiration: String.t() | nil,
            message: String.t() | nil
          }
  end

  defmodule DueChargeInput do
    @moduledoc "The fields of a charge with a due date (pixCharge.buildDue), all text (pixCharge.R3)."
    defstruct [
      :receiver,
      :amount,
      :due_date,
      :payer_tax_id,
      :payer_name,
      :validity_days,
      :fine_type,
      :fine_value,
      :interest_type,
      :interest_value,
      :rebate_type,
      :rebate_value,
      :discount_type,
      :discount_value,
      :discount_date,
      :message
    ]

    @type t :: %__MODULE__{
            receiver: String.t() | nil,
            amount: String.t() | nil,
            due_date: String.t() | nil,
            payer_tax_id: String.t() | nil,
            payer_name: String.t() | nil,
            validity_days: String.t() | nil,
            fine_type: String.t() | nil,
            fine_value: String.t() | nil,
            interest_type: String.t() | nil,
            interest_value: String.t() | nil,
            rebate_type: String.t() | nil,
            rebate_value: String.t() | nil,
            discount_type: String.t() | nil,
            discount_value: String.t() | nil,
            discount_date: String.t() | nil,
            message: String.t() | nil
          }
  end

  @txid ~r/\A[0-9A-Za-z]{26,35}\z/

  @doc "Whether `value` is the txid of a charge: 26 to 35 letters and digits, trimmed (pixCharge.R1). A value that is not text gives `false`."
  @spec valid_txid?(term()) :: boolean()
  def valid_txid?(value) do
    case Normalise.trimmed(value) do
      nil -> false
      text -> Regex.match?(@txid, text)
    end
  end

  @doc """
  The JSON body of an immediate charge, for `PUT /cob/{txid}` or `POST /cob` of the Pix API (pixCharge.R3). It sends
  nothing. Errors are `invalid_argument` for the first field that is wrong, in the order of the record.
  """
  @spec build_immediate(term()) :: {:ok, String.t()} | {:error, Error.t()}
  def build_immediate(%ImmediateChargeInput{} = fields), do: Body.immediate(fields)
  def build_immediate(_other), do: {:error, not_a_record("pixCharge.buildImmediate")}

  @doc "Like `build_immediate/1`, raising on error."
  @spec build_immediate!(term()) :: String.t()
  def build_immediate!(fields) do
    fields
    |> build_immediate()
    |> Error.unwrap!()
  end

  @doc """
  The JSON body of a charge with a due date, for `PUT /cobv/{txid}` of the Pix API (pixCharge.R3). It sends nothing and
  has no clock: the PSP refuses a due date in the past. The errors are those of `build_immediate/1`.
  """
  @spec build_due(term()) :: {:ok, String.t()} | {:error, Error.t()}
  def build_due(%DueChargeInput{} = fields), do: Body.due(fields)
  def build_due(_other), do: {:error, not_a_record("pixCharge.buildDue")}

  @doc "Like `build_due/1`, raising on error."
  @spec build_due!(term()) :: String.t()
  def build_due!(fields) do
    fields
    |> build_due()
    |> Error.unwrap!()
  end

  @doc """
  The last day a charge with a due date can be paid, as an ISO date (pixCharge.R16). A due date that is not a business day
  moves to the next one, `validityDays` calendar days are counted from it, and the last day moves the same way.
  `closedDays` lists the holidays of the payer's city, which the library does not know. Pass `[]` for none. `uf` adds that
  state's holidays (pixCharge.R17).

  Errors: `invalid_input` for a bad due date, `invalid_argument` for bad `validityDays`, `closedDays` or options,
  `unsupported` for a UF whose holidays are on hold, `out_of_range` past 9999-12-31.
  """
  @spec get_last_payment_date(term(), term(), term(), keyword()) ::
          {:ok, String.t()} | {:error, Error.t()}
  def get_last_payment_date(due_date, validity_days, closed_days, opts \\ []),
    do: PaymentDate.get(due_date, validity_days, closed_days, opts)

  @doc "Like `get_last_payment_date/4`, raising on error."
  @spec get_last_payment_date!(term(), term(), term(), keyword()) :: String.t()
  def get_last_payment_date!(due_date, validity_days, closed_days, opts \\ []) do
    due_date
    |> get_last_payment_date(validity_days, closed_days, opts)
    |> Error.unwrap!()
  end

  defp not_a_record(function) do
    Error.bad_argument(
      function,
      "fields",
      "pixCharge.R3",
      "#{function}: fields must be an object"
    )
  end
end
