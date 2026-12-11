defmodule GoodFlowsWeb.PublicMarkdown do
  @moduledoc "Markdown pages with quoted YAML metadata and verbatim release notes."

  @doc "Renders a public page. JSON strings are valid YAML double-quoted scalars."
  def render(page) do
    fields =
      [
        type: page.type,
        account: page.account,
        project: page.project,
        canonical_url: page.canonical_url,
        json_url: page.json_url
      ] ++ extra(page)

    yaml =
      for {key, value} <- fields,
          not is_nil(value),
          do: [Atom.to_string(key), ": ", Jason.encode!(value), "\n"]

    ["---\n", yaml, "---\n\n", body(page)]
  end

  defp extra(%{type: :release, data: r}),
    do: [version: r.version, commit: r.commit, published_at: r.published_at]

  defp extra(%{type: :releases, next_cursor: cursor, next_url: url}),
    do: [next_cursor: cursor, next_url: next(url)]

  defp extra(_), do: []

  defp next(nil), do: nil
  defp next(url), do: url <> "&format=md"

  defp body(%{type: :account, account: account, data: data}) do
    rows =
      for p <- data.projects do
        [
          "- [#{display(p)}](#{p.url}) (#{p.slug})",
          if(p.description, do: ": #{escape(p.description)}", else: ""),
          "\n",
          if(p.latest_release, do: ["  - ", summary(p.latest_release)], else: "")
        ]
      end

    ["# #{account}\n\n## Projects\n\n", rows]
  end

  defp body(%{type: :project, data: p}) do
    links =
      for {label, url} <- [
            {"Homepage", p.homepage_url},
            {"Repository", p.repository_url},
            {"Releases", p.releases_url},
            {"Atom", p.atom_url}
          ],
          url != nil,
          do: "- [#{label}](<#{url}>)\n"

    [
      "# #{display(p)} (#{p.slug})\n\n",
      if(p.description, do: "#{escape(p.description)}\n\n", else: ""),
      links,
      if(p.install_command, do: "\n## Install\n\n    #{p.install_command}\n", else: ""),
      highlight(p),
      "\n## Recent releases\n\n",
      summaries(p.recent_releases)
    ]
  end

  defp body(%{type: :releases, project: project, data: rows, next_url: url}) do
    [
      "# #{project} releases\n\n",
      summaries(rows),
      if(url, do: "\n[Next page](#{next(url)})\n", else: "")
    ]
  end

  defp body(%{type: :release, project: project, data: r}),
    do: ["# #{project} #{r.version}\n\n", detail(r)]

  defp highlight(%{latest_release: nil}), do: ""

  defp highlight(%{latest_release: r, releases_url: url}),
    do: ["\n## [Latest release](#{url}/latest): [#{r.version}](#{r.url})\n\n", detail(r)]

  defp detail(r) do
    rows =
      for file <- r.files do
        "| #{file.name} | #{file.size} | #{file.sha256} | #{file.content_type} | <#{file.download_url}> |\n"
      end

    [
      "Commit: #{r.commit}\n\nPublished: #{DateTime.to_iso8601(r.published_at)}\n\n",
      r.notes,
      "\n\n## Files\n\n| Name | Size (bytes) | SHA256 | Content type | Download |\n| --- | ---: | --- | --- | --- |\n",
      rows
    ]
  end

  defp summaries(rows), do: for(r <- rows, do: ["- ", summary(r)])

  defp summary(r),
    do:
      "[#{r.version}](#{r.url}) — #{r.commit}, #{DateTime.to_iso8601(r.published_at)}, #{r.file_count} files\n"

  defp display(p), do: escape(p.name || p.slug)

  defp escape(value) do
    value
    |> String.replace(~r/[\\`*_{}\[\]#~|]|^ *(?:[-+]|\d+[.)])/, fn match ->
      {prefix, marker} = String.split_at(match, -1)
      prefix <> "\\" <> marker
    end)
    |> Phoenix.HTML.html_escape()
    |> Phoenix.HTML.safe_to_string()
  end
end
