defmodule GoodFlowsWeb.PublicAtom do
  @moduledoc "Atom 1.0 with sanitized HTML content encoded as XML character data."
  alias GoodFlowsWeb.ScenarioMarkdown

  @doc "Renders an absolute, self-linked release feed."
  def render(feed) do
    url = xml(feed.url)

    """
    <?xml version="1.0" encoding="utf-8"?>
    <feed xmlns="http://www.w3.org/2005/Atom">
      <id>#{url}.atom</id>
      <title>#{xml(feed.title)} releases</title>
      <updated>#{DateTime.to_iso8601(feed.updated)}</updated>
      <author><name>#{xml(feed.account)}</name></author>
      <link rel="self" href="#{url}.atom"/>
      <link rel="alternate" href="#{url}"/>
      #{Enum.map_join(feed.entries, &entry/1)}
    </feed>
    """
  end

  defp entry(r) do
    published = DateTime.to_iso8601(r.published_at)

    content =
      r.notes
      |> ScenarioMarkdown.to_html(only_scheme_links: true)
      |> Phoenix.HTML.safe_to_string()

    """
    <entry>
      <id>#{xml(r.url)}</id>
      <title>#{xml(r.version)}</title>
      <link rel="alternate" href="#{xml(r.url)}"/>
      <published>#{published}</published>
      <updated>#{published}</updated>
      <summary>Commit #{xml(r.commit)}</summary>
      <content type="html">#{xml(content)}</content>
      #{Enum.map_join(r.files, &enclosure/1)}
    </entry>
    """
  end

  defp enclosure(file) do
    ~s(<link rel="enclosure" href="#{xml(file.download_url)}" length="#{file.size}" type="#{xml(file.content_type)}"/>)
  end

  defp xml(text) do
    text
    |> String.replace(~r/[\x00-\x08\x0B\x0C\x0E-\x1F\x{FFFE}\x{FFFF}]/u, "")
    |> Phoenix.HTML.html_escape()
    |> Phoenix.HTML.safe_to_string()
  end
end
