# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.ReceivedInvoice.Document do
  @moduledoc """
  One document (`receivedInvoice.R8`). Its XML signature is not checked (`receivedInvoice.R9`).

  - `nsu` and `schema`: as sent, or nil.
  - `type`: `:invoice` (`nfeProc`), `:invoice_summary` (`resNFe`), `:event` (`procEventoNFe`), `:event_summary`
    (`resEvento`), `:other`, or `:unreadable`, whose NSU still counts.
  - `xml`: the text as sent, to store. Nil for bad base64, gzip or UTF-8, or a text over 1 MiB.
  - `key`: the NF-e key, or nil when it has none of the right shape.
  - `invoice` and `event`: nil when a field of theirs, the status apart, is absent, empty or comes twice.
  """

  alias BrasilInterface.Apis.DocumentNumbers
  alias BrasilInterface.Apis.Xml
  alias BrasilInterface.ReceivedInvoice.Event
  alias BrasilInterface.ReceivedInvoice.Invoice

  defstruct [:nsu, :schema, :type, :xml, :key, :invoice, :event]

  @type t :: %__MODULE__{
          nsu: String.t() | nil,
          schema: String.t() | nil,
          type: :invoice | :invoice_summary | :event | :event_summary | :other | :unreadable,
          xml: String.t() | nil,
          key: String.t() | nil,
          invoice: Invoice.t() | nil,
          event: Event.t() | nil
        }

  # The namespace of the reply and of every document. It is a name, and nothing is opened there.
  @nfe "http://www.portalfiscal.inf.br/nfe"
  # After gzip (receivedInvoice.R4).
  @max_size 1024 * 1024
  # receivedInvoice.R5
  @max_tags 150_000

  # By the cStat of a protocol: MOC 7.0, Anexo I, 4.4.1 and 4.4.3.
  @protocol_status %{
    "100" => :authorized,
    "150" => :authorized,
    "101" => :cancelled,
    "151" => :cancelled,
    "110" => :denied,
    "301" => :denied,
    "302" => :denied,
    "303" => :denied
  }
  # By the cSitNFe of a summary: NT 2014.002, 3.11.1.
  @summary_status %{"1" => :authorized, "2" => :denied, "3" => :cancelled}

  @doc false
  # The document of a docZip. One that cannot be read is :unreadable, and no error.
  @spec read(Xml.t()) :: t()
  def read(zipped) do
    xml = unzipped(zipped.text)
    document = content(xml && Xml.parse(xml, @max_tags))

    %{
      document
      | nsu: zipped.attributes["NSU"],
        schema: zipped.attributes["schema"],
        xml: xml,
        key: if(DocumentNumbers.key_shape?(document.key), do: document.key)
    }
  end

  @doc false
  # The text at a path of NF-e elements, or empty when it is absent or comes twice.
  @spec text_at(Xml.t() | nil, [String.t()]) :: String.t()
  def text_at(element, path) do
    case Xml.at(element, @nfe, path) do
      nil -> ""
      found -> found.text
    end
  end

  # The type, the key and the fields. Each path is in the rules, under "Fields".
  defp content(nil), do: %__MODULE__{type: :unreadable, key: ""}

  defp content(%Xml{namespace: @nfe, name: "nfeProc"} = root) do
    info = Xml.at(root, @nfe, ["NFe", "infNFe"])

    %__MODULE__{
      type: :invoice,
      key: key_of(info),
      invoice:
        invoice(Xml.at(info, @nfe, ["emit"]), %Invoice{
          issued_at: text_at(info, ["ide", "dhEmi"]),
          total: text_at(info, ["total", "ICMSTot", "vNF"]),
          status: @protocol_status[text_at(root, ["protNFe", "infProt", "cStat"])]
        })
    }
  end

  defp content(%Xml{namespace: @nfe, name: "resNFe"} = root) do
    %__MODULE__{
      type: :invoice_summary,
      key: text_at(root, ["chNFe"]),
      invoice:
        invoice(root, %Invoice{
          issued_at: text_at(root, ["dhEmi"]),
          total: text_at(root, ["vNF"]),
          status: @summary_status[text_at(root, ["cSitNFe"])]
        })
    }
  end

  defp content(%Xml{namespace: @nfe, name: "procEventoNFe"} = root) do
    info = Xml.at(root, @nfe, ["evento", "infEvento"])

    %__MODULE__{
      type: :event,
      key: text_at(info, ["chNFe"]),
      event:
        event(info, %Event{
          description: text_at(info, ["detEvento", "descEvento"]),
          # The protocol of the event itself: detEvento may have the one of the invoice.
          protocol: text_at(root, ["retEvento", "infEvento", "nProt"])
        })
    }
  end

  defp content(%Xml{namespace: @nfe, name: "resEvento"} = root) do
    %__MODULE__{
      type: :event_summary,
      key: text_at(root, ["chNFe"]),
      event:
        event(root, %Event{
          description: text_at(root, ["xEvento"]),
          protocol: text_at(root, ["nProt"])
        })
    }
  end

  defp content(_other), do: %__MODULE__{type: :other, key: ""}

  defp key_of(%Xml{attributes: %{"Id" => "NFe" <> key}}), do: key
  defp key_of(_other), do: ""

  # The fields of an invoice, or nil when one has no value (receivedInvoice.R9). A layout has a CNPJ or a CPF, so
  # both is a field that comes twice.
  defp invoice(issuer, invoice) do
    tax_id =
      case Xml.children(issuer, @nfe, "CNPJ") ++ Xml.children(issuer, @nfe, "CPF") do
        [one] -> one.text
        _none_or_many -> ""
      end

    whole(%{invoice | issuer_tax_id: tax_id, issuer_name: text_at(issuer, ["xNome"])})
  end

  defp event(info, event) do
    whole(%{
      event
      | code: text_at(info, ["tpEvento"]),
        sequence: text_at(info, ["nSeqEvento"]),
        occurred_at: text_at(info, ["dhEvento"])
    })
  end

  defp whole(fields), do: if("" not in Map.values(fields), do: fields)

  # The text of a docZip, or nil for bad base64, gzip or UTF-8, or a text over the limit.
  defp unzipped(content) do
    # Not String.replace/3: it makes a list of every space first, some gigabytes for a hostile text.
    packed = for <<byte <- content>>, byte not in ~c" \t\r\n", into: "", do: <<byte>>

    with {:ok, zipped} <- Base.decode64(packed),
         {:ok, text} <- inflated(zipped),
         true <- String.valid?(text) do
      text
    else
      _bad -> nil
    end
  end

  # The bytes of a gzip, its members in a row read as one. The end is refused when a member is cut or when other
  # bytes come after it.
  defp inflated(zipped) do
    z = :zlib.open()

    try do
      # 31 is gzip only, with its largest window.
      :ok = :zlib.inflateInit(z, 31, :reset)

      with {:ok, _bytes} = whole <- some(z, :zlib.safeInflate(z, zipped), "") do
        :ok = :zlib.inflateEnd(z)
        whole
      end
    rescue
      _data_error in ErlangError -> :error
    after
      :zlib.close(z)
    end
  end

  # Stops at the limit, before a gzip bomb fills the memory.
  defp some(z, {more, piece}, before) do
    bytes = before <> IO.iodata_to_binary(piece)

    cond do
      byte_size(bytes) > @max_size -> :error
      more == :finished -> {:ok, bytes}
      true -> some(z, :zlib.safeInflate(z, []), bytes)
    end
  end
end
