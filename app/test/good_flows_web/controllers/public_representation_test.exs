defmodule GoodFlowsWeb.PublicRepresentationTest do
  use ExUnit.Case, async: true

  alias GoodFlowsWeb.{PublicFormat, PublicMarkdown}

  test "a quoted comma, including after an escaped quote, does not split a media range" do
    for profile <- [~S|"a,b"|, ~S|"a\",b"|] do
      accept = "text/html;profile=#{profile};q=0, application/json;q=0.5"
      assert PublicFormat.negotiate(nil, [accept]) == {:ok, :json}
    end
  end

  test "project metadata stays literal in account links and before project links and files" do
    url = "https://example.org/p/acme/cli"

    file = %{
      name: "cli",
      size: 12,
      sha256: String.duplicate("a", 64),
      content_type: "text/plain",
      download_url: url <> "/releases/v1/files/cli"
    }

    release = %{
      version: "v1",
      url: url <> "/releases/v1",
      files: [file],
      file_count: 1,
      commit: String.duplicate("a", 40),
      published_at: ~U[2026-12-10 00:00:00Z],
      notes: "**New**"
    }

    project = %{
      name: "CLI](https://wrong.example) [tool",
      slug: "cli",
      description: "```",
      url: url,
      homepage_url: "https://example.org",
      repository_url: nil,
      releases_url: url <> "/releases",
      atom_url: url <> "/releases.atom",
      install_command: nil,
      latest_release: release,
      recent_releases: [release]
    }

    account = render(:account, %{projects: [project]})
    assert LazyHTML.text(LazyHTML.query(account, "a:first-child")) =~ project.name
    assert url in LazyHTML.attribute(LazyHTML.query(account, "a"), "href")

    page = render(:project, project)
    links = LazyHTML.attribute(LazyHTML.query(page, "a"), "href")
    assert project.homepage_url in links
    assert project.releases_url in links
    assert release.url in links
    assert LazyHTML.text(LazyHTML.query(page, "strong")) == "New"
    assert LazyHTML.attribute(LazyHTML.query(page, "table a"), "href") == [file.download_url]
  end

  defp render(type, data) do
    %{
      type: type,
      account: "acme",
      project: "cli",
      data: data,
      canonical_url: "https://example.org",
      json_url: "https://example.org?format=json"
    }
    |> PublicMarkdown.render()
    |> IO.iodata_to_binary()
    |> MDEx.to_html!(extension: [table: true])
    |> LazyHTML.from_fragment()
  end
end
