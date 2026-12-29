# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.PixAutomatic do
  @moduledoc """
  Pix Automatico for the Pix API: the recurrence, its confirmation and its charges (pixAutomatic.R1 to R16). The
  builders check the fields and send nothing. The readers read the notifications the PSP sends, and the library receives
  nothing itself: the HTTP client and the server are yours.

  A notification does not prove the payment, as for `BrasilInterface.PixPayment`. Amounts are text such as `"35.00"`,
  days are `YYYY-MM-DD`, and the keys of the returned maps are snake_case.
  """

  alias BrasilInterface.Error
  alias BrasilInterface.PixAutomatic.Body
  alias BrasilInterface.PixAutomatic.Id
  alias BrasilInterface.PixAutomatic.Notice
  alias BrasilInterface.PixFields

  @shape "pixAutomatic.R3"

  defmodule RecurrenceInput do
    @moduledoc "The fields of a recurrence (pixAutomatic.buildRecurrence), all text (pixAutomatic.R3)."
    defstruct [
      :contract,
      :payer_tax_id,
      :payer_name,
      :start_date,
      :frequency,
      :retry_policy,
      :end_date,
      :description,
      :amount,
      :minimum_amount,
      :location,
      :txid
    ]

    @type t :: %__MODULE__{
            contract: String.t() | nil,
            payer_tax_id: String.t() | nil,
            payer_name: String.t() | nil,
            start_date: String.t() | nil,
            frequency: String.t() | nil,
            retry_policy: String.t() | nil,
            end_date: String.t() | nil,
            description: String.t() | nil,
            amount: String.t() | nil,
            minimum_amount: String.t() | nil,
            location: String.t() | nil,
            txid: String.t() | nil
          }
  end

  defmodule ConfirmationInput do
    @moduledoc "The fields of the request that asks the payer to confirm (pixAutomatic.buildConfirmation), all text."
    defstruct [:recurrence_id, :expires_at, :payer_tax_id, :ispb, :account, :branch]

    @type t :: %__MODULE__{
            recurrence_id: String.t() | nil,
            expires_at: String.t() | nil,
            payer_tax_id: String.t() | nil,
            ispb: String.t() | nil,
            account: String.t() | nil,
            branch: String.t() | nil
          }
  end

  defmodule RecurringChargeInput do
    @moduledoc "The fields of a charge of a recurrence (pixAutomatic.buildCharge), all text (pixAutomatic.R3)."
    defstruct [
      :recurrence_id,
      :amount,
      :due_date,
      :account,
      :account_type,
      :branch,
      :adjust_to_business_day,
      :message
    ]

    @type t :: %__MODULE__{
            recurrence_id: String.t() | nil,
            amount: String.t() | nil,
            due_date: String.t() | nil,
            account: String.t() | nil,
            account_type: String.t() | nil,
            branch: String.t() | nil,
            adjust_to_business_day: String.t() | nil,
            message: String.t() | nil
          }
  end

  @typedoc "What a recurrence id says (pixAutomatic.R2)."
  @type recurrence_id_info :: %{allows_retry: boolean(), ispb: String.t(), created_on: String.t()}

  @typedoc "A recurrence that changed. `reason_code` and `reason` come from the rejection or the cancellation."
  @type recurrence_notice :: %{
          recurrence_id: String.t(),
          status: String.t(),
          reason_code: String.t() | nil,
          reason: String.t() | nil
        }

  @typedoc "A charge of a recurrence that changed."
  @type charge_notice :: %{
          recurrence_id: String.t(),
          status: String.t(),
          reason_code: String.t() | nil,
          reason: String.t() | nil,
          txid: String.t(),
          amount: String.t() | nil
        }

  @doc "Whether `value`, trimmed, is a recurrence id (pixAutomatic.R1). It never raises, whatever the value."
  @spec valid_recurrence_id?(term()) :: boolean()
  def valid_recurrence_id?(value), do: Id.valid?(value)

  @doc """
  What a recurrence id says: whether a charge can be tried again after its due date, the ISPB and the day it was created
  (pixAutomatic.R2). An id that is not valid is `invalid_input`.
  """
  @spec get_recurrence_info(term()) :: {:ok, recurrence_id_info()} | {:error, Error.t()}
  def get_recurrence_info(value), do: Id.info(value)

  @doc "Like `get_recurrence_info/1`, raising on error."
  @spec get_recurrence_info!(term()) :: recurrence_id_info()
  def get_recurrence_info!(value) do
    value
    |> get_recurrence_info()
    |> Error.unwrap!()
  end

  @doc """
  The JSON body that creates a recurrence, for `POST /rec` of the Pix API (pixAutomatic.R3). It sends nothing. Errors are
  `invalid_argument` for the first field that is wrong, in the order of the record.
  """
  @spec build_recurrence(term()) :: {:ok, String.t()} | {:error, Error.t()}
  def build_recurrence(%RecurrenceInput{} = fields), do: Body.recurrence(fields)

  def build_recurrence(_other),
    do: {:error, PixFields.not_a_record("pixAutomatic.buildRecurrence", @shape)}

  @doc "Like `build_recurrence/1`, raising on error."
  @spec build_recurrence!(term()) :: String.t()
  def build_recurrence!(fields) do
    fields
    |> build_recurrence()
    |> Error.unwrap!()
  end

  @doc """
  The JSON body that asks the payer to confirm a recurrence, for `POST /solicrec` of the Pix API (pixAutomatic.R3). It
  sends nothing. The errors are those of `build_recurrence/1`.
  """
  @spec build_confirmation(term()) :: {:ok, String.t()} | {:error, Error.t()}
  def build_confirmation(%ConfirmationInput{} = fields), do: Body.confirmation(fields)

  def build_confirmation(_other),
    do: {:error, PixFields.not_a_record("pixAutomatic.buildConfirmation", @shape)}

  @doc "Like `build_confirmation/1`, raising on error."
  @spec build_confirmation!(term()) :: String.t()
  def build_confirmation!(fields) do
    fields
    |> build_confirmation()
    |> Error.unwrap!()
  end

  @doc """
  The JSON body of a charge of a recurrence, for `PUT /cobr/{txid}` or `POST /cobr` of the Pix API (pixAutomatic.R3). It
  sends nothing. The errors are those of `build_recurrence/1`.
  """
  @spec build_charge(term()) :: {:ok, String.t()} | {:error, Error.t()}
  def build_charge(%RecurringChargeInput{} = fields), do: Body.charge(fields)

  def build_charge(_other),
    do: {:error, PixFields.not_a_record("pixAutomatic.buildCharge", @shape)}

  @doc "Like `build_charge/1`, raising on error."
  @spec build_charge!(term()) :: String.t()
  def build_charge!(fields) do
    fields
    |> build_charge()
    |> Error.unwrap!()
  end

  @doc """
  The recurrences of a notification, in order (pixAutomatic.R15). Errors are `invalid_input` for a body that is not the
  JSON of a recurrence notification.
  """
  @spec get_recurrences(term()) :: {:ok, [recurrence_notice()]} | {:error, Error.t()}
  def get_recurrences(body), do: Notice.recurrences(body)

  @doc "Like `get_recurrences/1`, raising on error."
  @spec get_recurrences!(term()) :: [recurrence_notice()]
  def get_recurrences!(body) do
    body
    |> get_recurrences()
    |> Error.unwrap!()
  end

  @doc """
  The charges of a recurrence in a notification, in order (pixAutomatic.R16). The errors are those of `get_recurrences/1`.
  """
  @spec get_charges(term()) :: {:ok, [charge_notice()]} | {:error, Error.t()}
  def get_charges(body), do: Notice.charges(body)

  @doc "Like `get_charges/1`, raising on error."
  @spec get_charges!(term()) :: [charge_notice()]
  def get_charges!(body) do
    body
    |> get_charges()
    |> Error.unwrap!()
  end
end
