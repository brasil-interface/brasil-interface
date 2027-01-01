# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.ReceivedInvoiceDocumentTest do
  # Hostile documents. Not async: the atom count and the memory are global.
  use ExUnit.Case, async: false

  alias BrasilInterface.Apis.Xml
  alias BrasilInterface.ReceivedInvoice.Document

  @mebibyte 1024 * 1024

  defp parse(text), do: Xml.parse(text, 150_000)

  # The document of a docZip with these bytes.
  defp unzipped(bytes) do
    zipped = parse("<docZip>#{Base.encode64(bytes)}</docZip>")
    Document.read(zipped)
  end

  describe "hostile documents" do
    test "a gzip that is cut or has more after it is unreadable" do
      whole = :zlib.gzip("<a/>")
      assert unzipped(whole).type == :other

      for size <- 0..(byte_size(whole) - 1),
          do: assert(unzipped(binary_part(whole, 0, size)).xml == nil)

      for more <- [
            <<0>>,
            <<0x1F>>,
            <<0x1F, 0x8B>>,
            binary_part(whole, 0, 10),
            :zlib.compress("x")
          ],
          do: assert(unzipped(whole <> more).xml == nil)

      assert unzipped(:zlib.compress("<a/>")).xml == nil
      assert %{xml: "", type: :unreadable} = unzipped(:zlib.gzip(""))
    end

    test "a gzip of 512 MiB is read up to the limit" do
      spaces = String.duplicate(" ", @mebibyte)
      member = :zlib.gzip(spaces)
      bomb = String.duplicate(member, 512)
      :erlang.garbage_collect()
      before = :erlang.memory(:total)
      {time, document} = :timer.tc(fn -> unzipped(bomb) end)
      assert document.xml == nil
      assert time < 2_000_000
      assert :erlang.memory(:total) - before < 128 * @mebibyte
    end

    test "spaces around a base64 take little memory" do
      zipped = :zlib.gzip("<a/>")
      content = String.duplicate(" ", 15 * @mebibyte) <> Base.encode64(zipped)
      # In words. A process over it is killed.
      limit = %{size: div(64 * @mebibyte, 8), kill: true, error_logger: false}

      {pid, ref} =
        :erlang.spawn_opt(
          fn -> exit({:read, Document.read(%Xml{attributes: %{}, text: content}).type}) end,
          [:monitor, max_heap_size: limit]
        )

      assert_receive {:DOWN, ^ref, :process, ^pid, {:read, :other}}, 10_000
    end

    test "hostile XML takes neither the memory nor the time" do
      many = fn part, size -> String.duplicate(part, div(size, byte_size(part))) end
      half = div(@mebibyte, 2)

      texts = [
        {many.("<a>", half) <> many.("</a>", div(half, 3) * 4), false},
        {"<a>" <> String.duplicate("<b>x</b>", 74_999) <> "</a>", true},
        {"<a" <> Enum.map_join(1..1_000, &" a#{&1}=''") <> "/>", true},
        {many.("<a>", @mebibyte), false},
        {"<a>" <> many.("&amp;", @mebibyte) <> "</a>", true},
        {"<a xmlns='#{many.("u", 256)}'/>", true},
        {"<a xmlns='#{many.("u", 257)}'/>", false},
        {"<a>" <> many.("<![CDATA[", @mebibyte), false},
        {"<a>" <> many.("<!--", @mebibyte), false},
        {"<a>" <> many.("<?a ", @mebibyte), false},
        {"<a " <> many.(" ", @mebibyte) <> "/>", true},
        {"<!DOCTYPE a [" <> many.("%a;", @mebibyte), false},
        {"<!DOCTYPE a [" <> many.("<!ENTITY a \"", @mebibyte), false},
        {many.("<!---->", @mebibyte) <> "<a/>", true}
      ]

      {time, _done} =
        :timer.tc(fn ->
          for {text, read?} <- texts,
              do: assert(parse(text) != nil == read?, String.slice(text, 0, 20))
        end)

      assert time < 10_000_000
    end

    test "text and a DOCTYPE around the root are refused, comments are not" do
      for text <- [
            "<a/>x",
            "<a></a> x",
            "x<a/>",
            "<a></a><b/>",
            "<a></a><![CDATA[ ]]>",
            "<a></a><!-- open",
            "<a></a><!DOCTYPE a>",
            "<!-- x --><?x?>\n<!DOCTYPE a><a/>",
            "<?x <a/>"
          ],
          do: assert(parse(text) == nil, text)

      for text <- [" \n<!-- x --><a/><?b?>\n", "<a></a>\n<!-- x --> <?b?>\t"],
          do: assert(%Xml{name: "a"} = parse(text))
    end

    test "text of only spaces is text" do
      assert %Xml{text: " \n"} = parse("<a> \n</a>")
    end

    test "one byte order mark is skipped, and the declared encoding is ignored" do
      assert %Xml{} = parse("\uFEFF<a/>")
      assert parse("\uFEFF\uFEFF<a/>") == nil

      for encoding <- ["ISO-8859-1", "utf-16", "invented"],
          do:
            assert(
              %Xml{text: "é"} =
                parse(~s(<?xml version="1.0" encoding="#{encoding}"?><a>é</a>))
            )
    end

    test "a prefix without a namespace is refused, but xml: is known" do
      for text <- ["<p:a/>", "<a><p:b/></a>", "<a p:b='1'/>"], do: assert(parse(text) == nil)

      assert %Xml{attributes: %{"b" => "1"}} =
               parse("<a xml:lang='x' xmlns:p='u' p:b='2' b='1'/>")
    end

    test "a document is of the namespace of the invoices" do
      for name <- ["nfeProc", "resNFe", "procEventoNFe", "resEvento"] do
        type = fn uri -> unzipped(:zlib.gzip(~s(<#{name} xmlns="#{uri}"/>))).type end
        assert type.("x") == :other
        assert type.("http://www.portalfiscal.inf.br/nfe") != :other
      end
    end

    test "no atom is made from a document" do
      text = fn mark ->
        Enum.map_join(
          1..500,
          &"<#{mark}#{&1} xmlns:#{mark}x#{&1}='#{mark}u#{&1}' #{mark}a#{&1}='v'/>"
        )
      end

      assert %Xml{} = parse("<a>#{text.("warm")}</a>")
      before = :erlang.system_info(:atom_count)
      assert %Xml{} = parse("<a>#{text.("cold")}</a>")
      assert :erlang.system_info(:atom_count) - before < 100
    end
  end
end
