defmodule GoodFlowsWeb.ScenarioMarkdownTest do
  use ExUnit.Case, async: true

  alias GoodFlowsWeb.ScenarioMarkdown

  defp render(text) do
    text
    |> ScenarioMarkdown.to_html()
    |> Phoenix.HTML.safe_to_string()
    |> LazyHTML.from_fragment()
  end

  defp count(doc, selector), do: doc |> LazyHTML.query(selector) |> Enum.count()

  test "raw HTML, event handlers and script links do not survive" do
    doc =
      render("""
      <script>alert(1)</script>

      Inline <img src=x onerror=alert(1)> and <b onclick="x()">bold</b>.

      [docs](javascript:alert(1)) and [ok](https://example.com)
      """)

    html = doc |> LazyHTML.to_html()

    assert count(doc, "script") == 0
    assert count(doc, "img") == 0
    assert count(doc, "[onerror]") == 0
    assert count(doc, "[onclick]") == 0
    refute html =~ "javascript:"
    refute html =~ "<script"

    # The script link keeps its text with an empty href.
    assert doc |> LazyHTML.query("a[href]") |> LazyHTML.attribute("href") == [
             "",
             "https://example.com"
           ]
  end

  test "fenced code renders as a code block without inline styles" do
    doc = render("```mermaid\ngraph TD; A-->B\n```\n")

    assert count(doc, "pre > code") == 1
    assert count(doc, "[style]") == 0
  end

  test "without only_scheme_links, images and upper-case schemes render as before" do
    doc = render("![rel](specs/p.png) ![proto](//evil.example/p.png) [Up](HTTPS://example.com)\n")

    assert doc |> LazyHTML.query("img") |> LazyHTML.attribute("src") == [
             "specs/p.png",
             "//evil.example/p.png"
           ]

    assert doc |> LazyHTML.query("a") |> Enum.count() == 1
    assert doc |> LazyHTML.query("a[href]") |> Enum.count() == 0
  end

  describe "keep_all" do
    defp keep_all(text) do
      text
      |> ScenarioMarkdown.to_html(keep_all: true)
      |> Phoenix.HTML.safe_to_string()
      |> LazyHTML.from_fragment()
    end

    test "shows raw HTML as sent, line by line, and keeps formatting around it" do
      doc =
        keep_all(
          "<details>\n<summary>S</summary>\n\n**in**\n\n</details>\n\nVec<String> <!-- c -->"
        )

      assert LazyHTML.text(doc) =~ ~r/<details>\s*<summary>S<\/summary>\s*in\s*<\/details>/
      assert LazyHTML.text(doc) =~ "Vec<String> <!-- c -->"
      assert count(doc, "pre > code") == 2
      assert count(doc, "strong") == 1
      assert count(doc, "details") == 0
    end

    test "shows a raw HTML block with its indentation and blank lines, as text" do
      blocks = [
        "<pre>\ndef a:\n    if b:\n\n        c\n</pre>",
        "<pre>\n  never closed\n\n    d",
        "<div>\n  <div>\n    <b>nested</b>\n  </div>\n</div>",
        "<div>\n  </code></pre><script>alert(1)</script>\n  <img src=x onerror=alert(1)>\n</div>",
        "<script>\n  alert(1)\n\n  alert(2)\n</script>",
        "<!-- &lt;\n\n    e -->"
      ]

      for block <- blocks,
          {first, next} <- [{"", ""}, {"- ", "  "}, {"> ", "> "}, {"3. > ", "   > "}] do
        [line | lines] = String.split(block, "\n")
        doc = keep_all(Enum.join([first <> line | Enum.map(lines, &(next <> &1))], "\n"))

        assert {first,
                doc |> LazyHTML.query("pre > code") |> LazyHTML.text() |> String.trim_trailing()} ==
                 {first, block}

        assert count(doc, "pre") == 1
        assert count(doc, "pre *") == 1
        for tag <- ~w(script img div b), do: assert(count(doc, tag) == 0)
      end
    end

    # A browser takes seconds to show tens of thousands of code blocks.
    test "shows raw HTML blocks that follow each other as one, with the lines between" do
      sent = "<div>\n\n  <b>\n\n\n<!-- a\n\n  b -->\n</div>\n"

      for {first, next} <- [{"", ""}, {"- ", "  "}, {"> ", "> "}] do
        lines = sent |> String.split("\n") |> Enum.map_join("\n", &(next <> &1))
        doc = keep_all(first <> String.replace_prefix(lines, next, "") <> "\n\nafter")
        assert {first, doc |> LazyHTML.query("pre") |> LazyHTML.text()} == {first, sent}
        assert count(doc, "pre") == 1
      end
    end

    test "leaves raw HTML inside a paragraph in its line" do
      doc = keep_all("An <b onclick=x>inline</b> tag")
      assert doc |> LazyHTML.query("p") |> LazyHTML.text() == "An <b onclick=x>inline</b> tag"
      assert count(doc, "p *") == 0
    end

    test "shows the address of images and of links it does not allow" do
      doc =
        keep_all("""
        [a](javascript:alert(1)) [b](lib/a.ex#L3) [c](HTTPS://example.com) ![d](https://x.example/p.png)

        > [![e](f.png)](//g)
        """)

      text = LazyHTML.text(doc)

      for shown <- [
            "a (javascript:alert(1))",
            "b (lib/a.ex#L3)",
            "d (https://x.example/p.png)",
            "e (f.png) (//g)"
          ],
          do: assert(text =~ shown)

      assert count(doc, "img") == 0
      assert doc |> LazyHTML.query("a") |> LazyHTML.attribute("href") == ["https://example.com"]
    end

    test "shows titles, and the address of a link without text" do
      doc =
        keep_all("""
        [a](docs/a.md "Title A") ![b](b.png "Title B") [](https://c.example "Title C") [![](d.png)](e.md)
        """)

      text = LazyHTML.text(doc)

      for shown <- [
            ~s|a (docs/a.md "Title A")|,
            ~s|b (b.png "Title B")|,
            "https://c.example",
            "(d.png) (e.md)"
          ],
          do: assert(text =~ shown)

      link = LazyHTML.query(doc, "a")
      assert LazyHTML.attribute(link, "href") == ["https://c.example"]
      assert LazyHTML.attribute(link, "title") == ["Title C"]
    end

    test "shows a table as its source lines when a row has more cells than its header" do
      doc =
        keep_all("""
        > | Check | Result |
        > |---|---|
        > | `é || b` in lib/a.ex | FAILED |
        > | \\| escaped | ok |
        """)

      assert count(doc, "table") == 0

      assert doc |> LazyHTML.query("blockquote pre") |> LazyHTML.text() == """
             | Check | Result |
             |---|---|
             | `é || b` in lib/a.ex | FAILED |
             | \\| escaped | ok |
             """

      for rows <- [
            "| `é \\| b` | ok |",
            "| é | ok | |  ",
            "é | ok",
            "| only |",
            "| a | b |\n| c |"
          ] do
        doc = keep_all("| Check | Result |\n|---|---|\n" <> rows)
        assert {rows, count(doc, "table")} == {rows, 1}
        assert count(doc, "pre") == 0
      end
    end

    test "keeps a number that starts a line of text it shows as source" do
      source = fn text -> text |> keep_all() |> LazyHTML.query("pre") |> LazyHTML.text() end
      table = ["2. Sev | b", "---|---", "x | y | z"]

      for {first, next} <- [{"", ""}, {"> ", "> "}, {"1. ", "   "}, {"-\t> ", "\t> "}] do
        text = first <> "intro\n" <> Enum.map_join(table, "\n", &(next <> &1))
        assert {first, source.(text)} == {first, Enum.join(table, "\n") <> "\n"}
      end

      for text <- [
            "[k]: /u 'one\n3. more'",
            "> [k]: /u 'one\n> 3. more'",
            "10. > [k]: /u 'one\n    > 3. more'",
            "- - [k]: /u 'one\n    3. more'"
          ] do
        shown = text |> keep_all() |> LazyHTML.text() |> String.split() |> Enum.join(" ")
        assert shown =~ "[k]: /u 'one 3. more'"
      end
    end

    test "shows what follows the language on a code fence" do
      doc = keep_all("```elixir lib/a.ex:42\nx = 1\n```\n\n~~~lib/b.ex\ny\n~~~\n\n```c++\nz\n```")

      assert doc |> LazyHTML.query("p") |> Enum.map(&LazyHTML.text/1) == [
               "elixir lib/a.ex:42",
               "lib/b.ex"
             ]

      assert count(doc, "pre") == 3
    end

    test "shows the numbers that were sent for a list not numbered from 1 up" do
      items = fn text ->
        text |> keep_all() |> LazyHTML.query("li") |> Enum.map(&LazyHTML.text/1)
      end

      assert items.("3. Third\n4. **Fourth**") == ["3. Third", "4. Fourth"]

      assert items.("7) ```\n   x\n   ```\n9) y") |> Enum.map(&String.split/1) == [
               ~w"7) x",
               ~w"9) y"
             ]

      # The parser leaves the definition between the two items out of the list.
      doc = keep_all("3. a\n\n   [k]: http://k.example\n4. b")
      assert LazyHTML.text(doc) =~ ~r/3\. a\s+\[k\]: http:\/\/k\.example\s+4\. b/

      split = "1. First\n\n```\ncode\n```\n\n2. Second\n3. Third"
      assert items.(split) == ["First", "2. Second", "3. Third"]
      assert count(keep_all(split), "ol") == 1

      for plain <- ["1. a\n2. b", "1. a\n1. b"] do
        assert items.(plain) == ["a", "b"]
        assert count(keep_all(plain), "ol") == 1
      end
    end

    test "shows the same with a byte order mark at the start" do
      for text <- ["[//]: # (1 FAILED)\n\n# Checks\n", "- [//]: # (1 FAILED)\n- b\n"] do
        html = text |> keep_all() |> LazyHTML.to_html()
        assert html =~ "1 FAILED"
        assert "\uFEFF#{text}" |> keep_all() |> LazyHTML.to_html() == html
      end
    end

    test "shows link reference definitions and nothing twice" do
      assert LazyHTML.text(keep_all("[only]: http://a.example")) =~ "[only]: http://a.example"

      text =
        """
        Head [k]
        ====

        [//]: # (hidden)

        - x

            code

        | a | b |
        |---|---|
        | [c] | d |

        ```
        [e]: f
        ```

        <div>
        [g]: h
        </div>

        > [l]: http://l.example
        > quoted

        1. [m]: http://m.example
        2. - y

             [n]: http://n.example

        [k]: http://k.example
        """
        |> keep_all()
        |> LazyHTML.text()

      for once <- [
            "Head",
            "[//]: # (hidden)",
            "[c]",
            "[e]: f",
            "[g]: h",
            "[k]: http://k",
            "[l]: http://l",
            "quoted",
            "[m]: http://m",
            "[n]: http://n"
          ],
          do: assert([_, _] = String.split(text, once))
    end
  end
end
