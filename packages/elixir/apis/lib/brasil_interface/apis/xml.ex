# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Apis.Xml do
  @moduledoc false
  # A tree of the elements of an XML text, read by the SAX parser of OTP. Never :xmerl_scan: it makes an atom of
  # each name, and atoms are never freed. XML with a DOCTYPE is refused, so no entity is expanded and no address
  # in it is opened (receivedInvoice.R5).

  defstruct [:namespace, :name, :attributes, children: [], text: ""]

  @typedoc "An element. Its text is empty when it has a child element."
  @type t :: %__MODULE__{
          namespace: String.t(),
          name: String.t(),
          attributes: %{optional(String.t()) => String.t()},
          children: [t()],
          text: String.t()
        }

  @bom "\uFEFF"

  # What an honest text never reaches, and a hostile one needs to take minutes.
  @max_namespaces 1_000
  @max_quotes 2_000
  @max_depth 100
  # In characters: each element has a copy of its namespace.
  @max_namespace 256

  @doc """
  The root, or nil when the text is not well-formed, has a DOCTYPE, or is over a limit: `max_tags` is how many `<`
  it may have. One byte order mark at the start is skipped.
  """
  @spec parse(String.t(), pos_integer()) :: t() | nil
  def parse(text, max_tags) do
    text = String.replace_prefix(text, @bom, "")
    start = after_misc(text)

    if not String.starts_with?(start, [@bom, "<!DOCTYPE"]) and
         within?(text, max_tags, @max_namespaces, @max_quotes),
       do: read(text)
  end

  # Counts down in the text itself, before the parser reads it, wherever they are. The quotes are the ones from
  # one `<` to the next.
  defp within?("<" <> rest, tags, namespaces, _quotes),
    do: tags > 0 and within?(rest, tags - 1, namespaces, @max_quotes)

  defp within?("xmlns" <> rest, tags, namespaces, quotes),
    do: namespaces > 0 and within?(rest, tags, namespaces - 1, quotes)

  defp within?(<<quote, rest::binary>>, tags, namespaces, quotes) when quote in [?", ?'],
    do: quotes > 0 and within?(rest, tags, namespaces, quotes - 1)

  defp within?(<<_byte, rest::binary>>, tags, namespaces, quotes),
    do: within?(rest, tags, namespaces, quotes)

  defp within?("", _tags, _namespaces, _quotes), do: true

  # With a byte order mark the parser reads UTF-8, whatever encoding the text declares.
  defp read(text) do
    options = [
      :disallow_entities,
      external_entities: :none,
      event_state: [],
      event_fun: &event/3
    ]

    case :xmerl_sax_parser.stream(@bom <> text, options) do
      {:ok, %__MODULE__{} = root, rest} -> if after_misc(rest) == "", do: root
      _not_well_formed -> nil
    end
  end

  # What is left after spaces, comments and processing instructions. The parser gives no event for a DOCTYPE with
  # no content, and may leave what comes after the root unread.
  defp after_misc(<<space, rest::binary>>) when space in ~c" \t\r\n", do: after_misc(rest)
  defp after_misc("<?" <> rest), do: past(rest, "?>")
  defp after_misc("<!--" <> rest), do: past(rest, "-->")
  defp after_misc(text), do: text

  defp past(text, mark) do
    case :binary.split(text, mark) do
      [_before, rest] -> after_misc(rest)
      [_open] -> "open"
    end
  end

  # The state is the open elements, the last one first; then the root, or :bad.
  defp event({:startElement, uri, _name, _qualified, _attributes}, _place, open)
       when length(open) == @max_depth or length(uri) > @max_namespace,
       do: :bad

  defp event({:startElement, uri, name, {prefix, _name}, attributes}, _place, open)
       when is_list(open) do
    unknown? = Enum.any?(attributes, fn {uri, prefix, _name, _value} -> unknown?(uri, prefix) end)

    if unknown? or unknown?(uri, prefix),
      do: :bad,
      else: [opened(uri, name, attributes) | open]
  end

  defp event({:endElement, _uri, _name, _qualified}, _place, [element | open]) do
    element = closed(element)

    case open do
      [] -> element
      [parent | rest] -> [%{parent | children: [element | parent.children]} | rest]
    end
  end

  # Text of only spaces has an event of its own.
  defp event({kind, text}, _place, [element | open])
       when kind in [:characters, :ignorableWhitespace],
       do: [%{element | text: element.text <> List.to_string(text)} | open]

  defp event(_other, _place, state), do: state

  # A prefix without a namespace: the parser lets it pass.
  defp unknown?(uri, prefix), do: prefix != [] and uri == []

  defp opened(uri, name, attributes) do
    attributes =
      for {[], [], name, value} <- attributes,
          into: %{},
          do: {List.to_string(name), List.to_string(value)}

    %__MODULE__{
      namespace: List.to_string(uri),
      name: List.to_string(name),
      attributes: attributes
    }
  end

  defp closed(%__MODULE__{children: []} = element), do: element
  defp closed(element), do: %{element | children: Enum.reverse(element.children), text: ""}

  @doc "Whether an element is there and has this name."
  @spec named?(t() | nil, String.t(), String.t()) :: boolean()
  def named?(element, namespace, name),
    do: match?(%__MODULE__{namespace: ^namespace, name: ^name}, element)

  @doc "The children with this name; none without an element."
  @spec children(t() | nil, String.t(), String.t()) :: [t()]
  def children(nil, _namespace, _name), do: []

  def children(element, namespace, name),
    do: Enum.filter(element.children, &named?(&1, namespace, name))

  @doc "The element at the end of a path of names, or nil when one of them is absent or comes twice."
  @spec at(t() | nil, String.t(), [String.t()]) :: t() | nil
  def at(element, namespace, path) do
    Enum.reduce(path, element, fn name, from ->
      case children(from, namespace, name) do
        [one] -> one
        _none_or_many -> nil
      end
    end)
  end
end
