defmodule EuVatNumber.MixProject do
  use Mix.Project

  @version "0.2.0"
  @source_url "https://github.com/tulumlabs/eu_vat_number"

  def project do
    [
      app: :eu_vat_number,
      version: @version,
      elixir: "~> 1.17",
      deps: deps(),
      description:
        "Offline validation of EU VAT numbers by format and check digit, for all 27 member states, including every form of Spanish NIF (DNI, NIE, K, L, M and entities), and generation of valid Spanish NIFs.",
      package: [
        licenses: ["MIT"],
        links: %{"GitHub" => @source_url}
      ],
      docs: [
        main: "readme",
        extras: ["README.md", "CHANGELOG.md"],
        source_url: @source_url,
        source_ref: "v#{@version}"
      ]
    ]
  end

  def application, do: []

  defp deps do
    [
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.38", only: :dev, runtime: false}
    ]
  end
end
