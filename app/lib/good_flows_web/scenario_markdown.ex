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
      if Keyword.get(opts, :only_scheme_links, false) do
        document = MDEx.parse_document!(text, @options)
        {document, swaps} = if images, do: swap_images(document, images), else: {document, []}
        {unlink(document), swaps}
      else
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
