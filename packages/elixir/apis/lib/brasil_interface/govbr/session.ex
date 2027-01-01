# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Govbr.Session do
  @moduledoc """
  Who logged in (`govbr.R7`). `sub` is the CPF as gov.br sent it, `expires_at` is when the ID token ends, in
  seconds since 1970, and `level` is the account level, e.g. `gold`. A value gov.br did not send is `nil`.
  """

  defstruct [:sub, :issuer, :expires_at, :name, :email, :email_verified, :amr, :level]

  @type t :: %__MODULE__{
          sub: String.t(),
          issuer: String.t(),
          expires_at: number(),
          name: String.t() | nil,
          email: String.t() | nil,
          email_verified: boolean() | nil,
          amr: [String.t()] | nil,
          level: String.t() | nil
        }

  @doc false
  @spec read(map(), String.t()) :: t()
  def read(claims, issuer) do
    %__MODULE__{
      sub: claims["sub"],
      issuer: issuer,
      expires_at: claims["exp"],
      name: text(claims["name"]),
      email: text(claims["email"]),
      email_verified: verified(claims["email_verified"]),
      amr: texts(claims["amr"]),
      level: level(claims["reliability_info"])
    }
  end

  defp text(value), do: if(is_binary(value), do: value)

  # The guide shows the text "true" where OpenID Connect has a boolean (govbr.R7).
  defp verified(value) when value in [true, "true"], do: true
  defp verified(value) when value in [false, "false"], do: false
  defp verified(_other), do: nil

  defp texts(value), do: if(is_list(value) and Enum.all?(value, &is_binary/1), do: value)

  defp level(%{"level" => level}), do: text(level)
  defp level(_other), do: nil
end
