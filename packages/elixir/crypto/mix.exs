defmodule BrasilInterface.Crypto.MixProject do
  use Mix.Project

  def project do
    [
      app: :brasil_interface_crypto,
      version: "0.1.0",
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      deps: []
    ]
  end

  def application do
    [extra_applications: [:logger, :public_key, :crypto]]
  end
end
