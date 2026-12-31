# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.ReceivedInvoice.Reply do
  @moduledoc false
  # The answer in a SOAP reply and its documents, or its error (receivedInvoice.R5, R6).

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Xml
  alias BrasilInterface.ReceivedInvoice.Document
  alias BrasilInterface.ReceivedInvoice.Page

  @rule "receivedInvoice.R6"
  @soap "http://schemas.xmlsoap.org/soap/envelope/"
  @wsdl "http://www.portalfiscal.inf.br/nfe/wsdl/NFeDistribuicaoDFe"
  @nfe "http://www.portalfiscal.inf.br/nfe"
  @page_size 50
  # receivedInvoice.R5
  @max_tags 1_000

  @typedoc "The documents (none for 137 and 217) and the two positions, nil when they are not NSU."
  @type t :: %{
          documents: [Document.t()],
          last_nsu: String.t() | nil,
          max_nsu: String.t() | nil
        }

  @doc "Reads a reply. `field` is the argument that the query is about."
  @spec read(map(), String.t(), String.t()) :: {:ok, t()} | {:error, Error.t()}
  def read(%{status: 200, text: text}, fun, field) do
    root = Xml.parse(text, @max_tags)
    envelope = if Xml.named?(root, @soap, "Envelope"), do: root

    answer =
      envelope
      |> Xml.at(@soap, ["Body"])
      |> Xml.at(@wsdl, ["nfeDistDFeInteresseResponse", "nfeDistDFeInteresseResult"])
      |> Xml.at(@nfe, ["retDistDFeInt"])

    status = Document.text_at(answer, ["cStat"])

    cond do
      not Regex.match?(~r/\A[0-9]{3}\z/, status) -> bad_shape(fun)
      # It counts whatever else is wrong: the caller must wait.
      status == "656" -> too_many(fun, field, answer)
      Enum.any?(["ultNSU", "maxNSU", "loteDistDFeInt"], &twice?(answer, &1)) -> bad_shape(fun)
      true -> documents(status, fun, field, answer)
    end
  end

  def read(%{status: status}, fun, _field), do: upstream(fun, "HTTP #{status}")

  @doc "The page of a list. It needs both positions."
  @spec page(String.t(), t()) :: {:ok, Page.t()} | {:error, Error.t()}
  def page(fun, %{last_nsu: last, max_nsu: max}) when last == nil or max == nil,
    do: bad_shape(fun)

  # Only a 138 has documents: after a 137 the caller waits, whatever its numbers.
  def page(_fun, reply) do
    behind? = String.to_integer(reply.last_nsu) < String.to_integer(reply.max_nsu)
    {:ok, struct!(Page, Map.put(reply, :has_more, reply.documents != [] and behind?))}
  end

  @doc "The one document, or nil. One that says it is of another NSU or key than `asked` is a bad reply."
  @spec document(String.t(), String.t(), String.t(), t()) ::
          {:ok, Document.t() | nil} | {:error, Error.t()}
  def document(_fun, _field, _asked, %{documents: []}), do: {:ok, nil}

  def document(fun, field, asked, %{documents: [document]}) do
    if answers?(field, document, asked), do: {:ok, document}, else: bad_shape(fun)
  end

  defp answers?("key", %{key: key}, asked), do: key in [nil, asked]
  defp answers?("nsu", %{nsu: nil}, _asked), do: true

  # 7 is 000000000000007.
  defp answers?("nsu", %{nsu: nsu}, asked) do
    Regex.match?(~r/\A[0-9]+\z/, nsu) and
      String.trim_leading(nsu, "0") == String.trim_leading(asked, "0")
  end

  defp bad_shape(fun), do: upstream(fun, "the reply does not have the expected shape")

  defp twice?(answer, name), do: length(Xml.children(answer, @nfe, name)) > 1

  defp documents("138", fun, field, answer) do
    batch = Xml.at(answer, @nfe, ["loteDistDFeInt"])
    zipped = Xml.children(batch, @nfe, "docZip")
    most = if field == "afterNsu", do: @page_size, else: 1

    if length(zipped) in 1..most,
      do: {:ok, answer(answer, Enum.map(zipped, &Document.read/1))},
      else: bad_shape(fun)
  end

  defp documents("137", _fun, _field, answer), do: {:ok, answer(answer, [])}

  # A list has no "none", and it sends no key, so a 217 there is no answer to it.
  defp documents("217", _fun, field, answer) when field != "afterNsu",
    do: {:ok, answer(answer, [])}

  defp documents(status, fun, field, _answer), do: refusal(status, fun, field)

  defp answer(answer, documents),
    do: %{
      documents: documents,
      last_nsu: position(answer, "ultNSU"),
      max_nsu: position(answer, "maxNSU")
    }

  # An NSU of the reply without the XML spaces around it, or nil when it is not one.
  defp position(answer, name) do
    text = Document.text_at(answer, [name])

    case Regex.run(~r/\A[ \t\r\n]*([0-9]{1,15})[ \t\r\n]*\z/, text) do
      [_all, nsu] -> nsu
      nil -> nil
    end
  end

  # A caller of list_since who lost the position starts again from the one it has (NT 2014.002, 3.11.4.1).
  defp too_many(fun, field, answer) do
    last = if field == "afterNsu", do: position(answer, "ultNSU")
    known = if last, do: "; the last NSU is #{last}", else: ""
    message = "#{fun}: cStat 656: too many queries, wait one hour#{known}"
    {:error, Error.new(:rate_limited, fun, message, @rule, retry_after: 3600)}
  end

  # The error of a cStat, in our own words: the server's may quote the request. A code about an argument that the
  # function does not have is no answer to it.
  defp refusal(status, fun, _field)
       when status in ~w(280 281 282 283 284 285 286 472 473 593),
       do:
         {:error,
          Error.new(:auth, fun, "#{fun}: cStat #{status}: the certificate was refused", @rule)}

  defp refusal(status, fun, _field) when status in ~w(489 490),
    do: bad_input(fun, "taxId", "cStat #{status}: the taxId was refused")

  defp refusal("589", fun, field) when field != "key",
    do: bad_input(fun, field, "cStat 589: the NSU is over the last one")

  defp refusal(status, fun, "key")
       when status in ~w(236 614 615 616 617 618 619 632 640 641 653 654),
       do: bad_input(fun, "key", "cStat #{status}: no invoice is given for this key")

  defp refusal(status, fun, _field), do: upstream(fun, "cStat #{status}: the query was refused")

  defp bad_input(fun, field, what),
    do: {:error, Error.bad_input(fun, field, @rule, "#{fun}: #{what}")}

  defp upstream(fun, what), do: {:error, Error.new(:upstream, fun, "#{fun}: #{what}", @rule)}
end
