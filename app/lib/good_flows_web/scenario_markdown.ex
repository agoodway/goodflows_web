defmodule GoodFlowsWeb.ScenarioMarkdown do
  @moduledoc """
  Renders uploaded Markdown as HTML, in two layers: MDEx (CommonMark and
  GFM tables, strikethrough and autolinks) with raw HTML dropped at the
  parser and no syntax highlighting, then `HtmlSanitizeEx.markdown_html/1`,
  which keeps only its Markdown tags and attributes and only `http`,
  `https` and `mailto` links. The result is the only HTML a page marks
  safe.

  The change request page renders scenario sections with `to_html/1`.
  The stored change pages pass `only_scheme_links: true`, which also
  turns every link whose URL does not start with `http:`, `https:` or
  `mailto:` (relative, fragment, protocol-relative) into its text, and
  every image whose URL does not start with `http:` or `https:` into its
  alt text, before the HTML is rendered, since the sanitizer keeps links
  with no scheme. A kept URL's scheme is lower-cased, since the sanitizer
  matches schemes case-sensitively.

  An opened code review passes `keep_all: true`, so that a reader misses
  nothing its reviewer wrote. Raw HTML shows as the text that was sent,
  a block of it as a code block, which keeps its indentation. A link
  whose URL does not start with `http:`, `https:` or `mailto:` becomes
  its text followed by the URL, and so does every image, since the
  content security policy loads none from another site. Their titles
  follow the URL. A link without text shows its URL. Link reference
  definitions, which Markdown never displays, show as text, and so does
  what follows the language on a code fence. A table with a row of more
  cells than its header, which Markdown drops, shows as its source
  lines. An ordered list not numbered from 1 up shows the numbers that
  were sent as text, since the sanitizer drops `start`.
  """

  @options [
    extension: [table: true, strikethrough: true, autolink: true],
    render: [unsafe: false],
    syntax_highlight: nil
  ]

  @schemes ~w(http: https: mailto:)
  @image_schemes ~w(http: https:)

  @doc """
  The sanitized HTML of Markdown `text`, marked safe for HEEx.

  Option `:images`, with `only_scheme_links: true`, is a function given
  each Markdown image's URL and alt text before the link rules apply: when
  it returns HTML (`t:Phoenix.HTML.safe/0`), that HTML stands in for the
  image after sanitizing, and when it returns nil the image follows the
  rules above. The change editor uses it for cited artifacts.
  """
  @spec to_html(String.t(), keyword()) :: Phoenix.HTML.safe()
  # sobelow_skip ["XSS.Raw"]
  def to_html(text, opts \\ []) when is_binary(text) do
    images = Keyword.get(opts, :images)

    {source, swaps} =
      cond do
        Keyword.get(opts, :keep_all, false) ->
          {text |> MDEx.parse_document!(@options) |> show_unparsed(text) |> keep_all(), []}

        Keyword.get(opts, :only_scheme_links, false) ->
          document = MDEx.parse_document!(text, @options)
          {document, swaps} = if images, do: swap_images(document, images), else: {document, []}
          {unlink(document), swaps}

        true ->
          {text, []}
      end

    source
    |> MDEx.to_html!(@options)
    |> HtmlSanitizeEx.markdown_html()
    |> put_swaps(swaps)
    |> Phoenix.HTML.raw()
  end

  # Replaces each image `images` answers with a token of letters and
  # digits, which the renderer and the sanitizer pass through as text.
  defp swap_images(document, images) do
    prefix = "gfimage" <> Base.encode16(:crypto.strong_rand_bytes(8), case: :lower)
    {document, {swaps, _n}} = swap(document, images, prefix, {[], 0})
    {document, swaps}
  end

  defp swap(%MDEx.Image{url: url, nodes: nodes} = image, images, prefix, {swaps, n} = acc) do
    case images.(url, plain_text(nodes)) do
      nil ->
        {image, acc}

      html ->
        token = "#{prefix}x#{n}x"

        {%MDEx.Text{literal: token},
         {[{token, Phoenix.HTML.safe_to_string(html)} | swaps], n + 1}}
    end
  end

  defp swap(%{nodes: nodes} = node, images, prefix, acc) when is_list(nodes) do
    {nodes, acc} = Enum.map_reduce(nodes, acc, &swap(&1, images, prefix, &2))
    {%{node | nodes: nodes}, acc}
  end

  defp swap(node, _images, _prefix, acc), do: {node, acc}

  defp plain_text(nodes) when is_list(nodes), do: Enum.map_join(nodes, &plain_text/1)
  defp plain_text(%{literal: literal}) when is_binary(literal), do: literal
  defp plain_text(%{nodes: nodes}), do: plain_text(nodes)
  defp plain_text(_node), do: ""

  defp put_swaps(html, swaps),
    do: Enum.reduce(swaps, html, fn {token, swap}, html -> String.replace(html, token, swap) end)

  defp unlink(%{nodes: nodes} = node) when is_list(nodes),
    do: %{node | nodes: Enum.flat_map(nodes, &unlinked/1)}

  defp unlink(node), do: node

  defp unlinked(%MDEx.Link{url: url, nodes: nodes} = link) do
    case schemed(url, @schemes) do
      {:ok, url} -> [unlink(%{link | url: url})]
      :error -> Enum.flat_map(nodes, &unlinked/1)
    end
  end

  defp unlinked(%MDEx.Image{url: url, nodes: nodes} = image) do
    case schemed(url, @image_schemes) do
      {:ok, url} -> [unlink(%{image | url: url})]
      :error -> Enum.flat_map(nodes, &unlinked/1)
    end
  end

  defp unlinked(node), do: [unlink(node)]

  # The parser leaves link reference definitions and a table row's surplus
  # cells out of the document. The lines of a document, quote or list item
  # that none of its blocks covers are those definitions and blank lines.
  # The parser skips a byte order mark at the start of the text.
  defp show_unparsed(document, text) do
    lines =
      text
      |> String.replace_prefix("\uFEFF", "")
      |> String.split(["\r\n", "\r", "\n"])
      |> List.to_tuple()

    with_unparsed(document, lines, 1, tuple_size(lines), [])
  end

  # `within` holds the quotes and list items around the nodes, innermost first.
  defp with_unparsed(%{nodes: nodes} = container, lines, first, last, within) do
    {nodes, next} =
      Enum.flat_map_reduce(nodes, first, fn node, next ->
        %{start: {from, _}, end: {to, _}} = node.sourcepos
        block = in_block(node, lines, from, to, within)
        {definitions(lines, next, from - 1, within) ++ [block], to + 1}
      end)

    %{container | nodes: nodes ++ definitions(lines, next, last, within)}
  end

  defp in_block(%MDEx.List{} = list, lines, first, last, within),
    do: with_unparsed(list, lines, first, last, within)

  defp in_block(%MDEx.BlockQuote{} = quote, lines, first, last, within),
    do: with_unparsed(quote, lines, first, last, [:quote | within])

  defp in_block(%MDEx.ListItem{} = item, lines, first, last, within) do
    width = item.marker_offset + item.padding
    with_unparsed(item, lines, first, last, [{:item, first, width} | within])
  end

  defp in_block(%MDEx.Table{nodes: rows} = table, lines, first, last, within) do
    if Enum.any?(rows, &surplus_cells?(&1, lines)) do
      source = lines |> unmarked(first..last, within) |> Enum.map(&[&1, "\n"])
      %MDEx.CodeBlock{literal: IO.iodata_to_binary(source)}
    else
      table
    end
  end

  defp in_block(node, _lines, _first, _last, _within), do: node

  # Whether the row's line has more than pipes and spaces after its last cell.
  defp surplus_cells?(%{nodes: cells, sourcepos: %{start: {n, _}}}, lines) do
    line = elem(lines, n - 1)
    ends = for %{sourcepos: %{end: {^n, column}}} <- cells, do: column
    last = min(Enum.max(ends, fn -> 0 end), byte_size(line))
    line |> binary_part(last, byte_size(line) - last) |> String.match?(~r/[^|\s]/)
  end

  defp definitions(lines, first, last, within) do
    gap = lines |> unmarked(first..last//1, within) |> Enum.reject(&(&1 == ""))
    if match?(["[" <> _ | _], gap), do: [text_paragraph(gap)], else: []
  end

  # The lines without the markers of the quotes and list items around them.
  # A marker of none of these, such as the number that starts a line of a
  # definition's title, is text.
  defp unmarked(lines, numbers, within) do
    outermost_first = Enum.reverse(within)

    for n <- numbers do
      case elem(lines, n - 1) do
        "" -> ""
        line -> line |> expand_tabs("") |> content(n, outermost_first) |> String.trim()
      end
    end
  end

  defp content(line, n, [:quote | within]) do
    case line do
      ">" <> rest -> rest |> after_space() |> content(n, within)
      " >" <> rest -> rest |> after_space() |> content(n, within)
      "  >" <> rest -> rest |> after_space() |> content(n, within)
      "   >" <> rest -> rest |> after_space() |> content(n, within)
      continued -> continued
    end
  end

  defp content(line, n, [{:item, first, width} | within]) do
    case line do
      <<marker::binary-size(^width), rest::binary>> ->
        if n == first or String.trim(marker) == "", do: content(rest, n, within), else: line

      short ->
        if n == first, do: "", else: short
    end
  end

  # Markdown lets a paragraph's next line leave out the markers around it.
  defp content(line, _n, []), do: line

  defp after_space(" " <> rest), do: rest
  defp after_space(rest), do: rest

  # Tabs among the leading markers as the spaces they stand for.
  defp expand_tabs(<<?\t, rest::binary>>, marks) do
    spaces = String.duplicate(" ", 4 - rem(byte_size(marks), 4))
    expand_tabs(rest, <<marks::binary, spaces::binary>>)
  end

  defp expand_tabs(<<char, rest::binary>>, marks) when char in ~c" >-*+.)" or char in ?0..?9,
    do: expand_tabs(rest, <<marks::binary, char>>)

  defp expand_tabs(rest, marks), do: marks <> rest

  defp text_paragraph(lines) do
    nodes = lines |> Enum.map(&%MDEx.Text{literal: &1}) |> Enum.intersperse(%MDEx.LineBreak{})
    %MDEx.Paragraph{nodes: nodes}
  end

  defp keep_all(%{nodes: nodes} = node) when is_list(nodes),
    do: %{node | nodes: nodes |> join_html_blocks() |> Enum.flat_map(&kept/1)}

  defp keep_all(node), do: node

  # Raw HTML blocks with only blank lines between them as one, since a browser
  # takes seconds to show tens of thousands of code blocks.
  defp join_html_blocks([%MDEx.HtmlBlock{} = first, %MDEx.HtmlBlock{} | _] = nodes) do
    {blocks, rest} = Enum.split_while(nodes, &is_struct(&1, MDEx.HtmlBlock))

    {lines, _last} =
      Enum.map_reduce(blocks, nil, fn %{literal: literal, sourcepos: position}, last ->
        %{start: {from, _}, end: {to, _}} = position
        blank = String.duplicate("\n", from - (last || from - 1) - 1)
        {[blank, String.trim_trailing(literal, "\n"), "\n"], to}
      end)

    [%{first | literal: IO.iodata_to_binary(lines)} | join_html_blocks(rest)]
  end

  defp join_html_blocks([node | rest]), do: [node | join_html_blocks(rest)]
  defp join_html_blocks([]), do: []

  defp kept(%MDEx.HtmlBlock{literal: literal}), do: [%MDEx.CodeBlock{literal: literal}]

  defp kept(%MDEx.HtmlInline{literal: literal}), do: [%MDEx.Text{literal: literal}]

  defp kept(%MDEx.Link{url: url} = link) do
    case schemed(url, @schemes) do
      {:ok, url} ->
        link = keep_all(%{link | url: url})
        blank? = link.nodes |> plain_text() |> String.trim() == ""
        [if(blank?, do: %{link | nodes: [%MDEx.Text{literal: url}]}, else: link)]

      :error ->
        with_url(link)
    end
  end

  defp kept(%MDEx.Image{} = image), do: with_url(image)

  defp kept(%MDEx.CodeBlock{info: info} = block) do
    if String.match?(info, ~r/\A[\w+#-]*\z/), do: [block], else: [text_paragraph([info]), block]
  end

  defp kept(%MDEx.List{list_type: :ordered, nodes: items} = list) do
    list = keep_all(list)
    numbers = for %MDEx.ListItem{start: start} <- items, do: start

    if numbers == Enum.to_list(1..length(numbers)) or Enum.all?(numbers, &(&1 == 1)),
      do: [list],
      else: [%{list | list_type: :bullet, nodes: Enum.map(list.nodes, &numbered/1)}]
  end

  defp kept(node), do: [keep_all(node)]

  defp numbered(%MDEx.ListItem{start: start, delimiter: delimiter, nodes: nodes} = item) do
    number = %MDEx.Text{literal: "#{start}#{if delimiter == :paren, do: ")", else: "."} "}

    case nodes do
      [%MDEx.Paragraph{nodes: inlines} = first | rest] ->
        %{item | nodes: [%{first | nodes: [number | inlines]} | rest]}

      blocks ->
        %{item | nodes: [%MDEx.Paragraph{nodes: [number]} | blocks]}
    end
  end

  # A definition between two items, which `show_unparsed/2` adds.
  defp numbered(node), do: node

  defp with_url(%{url: url, title: title, nodes: nodes}) do
    title = if title in [nil, ""], do: "", else: ~s( "#{title}")
    Enum.flat_map(nodes, &kept/1) ++ [%MDEx.Text{literal: " (#{url}#{title})"}]
  end

  # The URL with its scheme in lower case when the scheme is one of
  # `schemes`, since the sanitizer matches schemes case-sensitively.
  defp schemed(url, schemes) when is_binary(url) do
    url = String.trim_leading(url)

    with [scheme, rest] <- String.split(url, ":", parts: 2),
         scheme = String.downcase(scheme) <> ":",
         true <- scheme in schemes do
      {:ok, scheme <> rest}
    else
      _other -> :error
    end
  end

  defp schemed(_url, _schemes), do: :error
end
