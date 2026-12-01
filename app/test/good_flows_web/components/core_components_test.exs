defmodule GoodFlowsWeb.CoreComponentsTest do
  use ExUnit.Case, async: true

  import Phoenix.Component
  import Phoenix.LiveViewTest
  import GoodFlowsWeb.CoreComponents

  alias Phoenix.LiveView.LiveStream

  describe "copy_button/1" do
    test "shows a copy's success and its failure visibly, not only to screen readers" do
      assigns = %{}

      doc =
        ~H"""
        <.copy_button id="copy-x" value="Lin-42" label="Copy ticket">Lin-42</.copy_button>
        """
        |> rendered_to_string()
        |> LazyHTML.from_fragment()

      copied = LazyHTML.query(doc, "#copy-x [data-copy-feedback=copied]")
      assert LazyHTML.text(copied) =~ "Copied"
      [class] = LazyHTML.attribute(copied, "class")
      refute class =~ "sr-only"
      assert class =~ "group-data-[copy-result=copied]:"

      failed = LazyHTML.query(doc, "#copy-x-failed[data-copy-feedback=failed]")

      assert failed |> LazyHTML.query("[data-copy-failed-message]") |> LazyHTML.text() =~
               "Copy failed: the browser gave no clipboard access. Select this and copy it by hand:"

      [class] = LazyHTML.attribute(failed, "class")
      refute class =~ "sr-only"
      assert class =~ "peer-data-[copy-result=failed]:"

      assert doc |> LazyHTML.query("#copy-x [aria-live][data-copy-status]") |> Enum.count() == 1
    end

    # Browsers do not select text inside a <button>, so the value a reader
    # copies by hand must sit outside it, as selectable text.
    test "on failure shows the value as selectable text outside the button" do
      assigns = %{}

      doc =
        ~H"""
        <.copy_button id="copy-x" value="Lin-42" label="Copy ticket">Lin-42</.copy_button>
        """
        |> rendered_to_string()
        |> LazyHTML.from_fragment()

      assert doc |> LazyHTML.query("button [data-copy-feedback=failed]") |> Enum.count() == 0
      assert doc |> LazyHTML.query("button#copy-x.peer") |> Enum.count() == 1
      assert doc |> LazyHTML.query("button#copy-x ~ #copy-x-failed") |> Enum.count() == 1

      [value] = doc |> LazyHTML.query("#copy-x-failed .select-all") |> Enum.to_list()
      assert LazyHTML.text(value) == "Lin-42"
    end

    # A short value must not split mid-id ("Lin-4" / "2"): it moves to the
    # next line whole, and only a value wider than the line breaks.
    test "on failure keeps a short value on one line" do
      assigns = %{}

      doc =
        ~H"""
        <.copy_button id="copy-x" value="Lin-42" label="Copy ticket">Lin-42</.copy_button>
        """
        |> rendered_to_string()
        |> LazyHTML.from_fragment()

      [class] = doc |> LazyHTML.query("#copy-x-failed .select-all") |> LazyHTML.attribute("class")
      classes = String.split(class)
      refute "break-all" in classes
      assert "inline-block" in classes
      assert "wrap-anywhere" in classes
    end

    # The failure message holds the value to copy by hand, so it stays until
    # the reader dismisses it or clicks the button again, not on a timer.
    test "on failure lets the reader dismiss the message" do
      assigns = %{}

      doc =
        ~H"""
        <.copy_button id="copy-x" value="Lin-42" label="Copy ticket">Lin-42</.copy_button>
        """
        |> rendered_to_string()
        |> LazyHTML.from_fragment()

      dismiss = LazyHTML.query(doc, "#copy-x-failed button[data-copy-dismiss]")
      assert Enum.count(dismiss) == 1
      assert LazyHTML.attribute(dismiss, "aria-label") == ["Dismiss copy failure"]
      [click] = LazyHTML.attribute(dismiss, "phx-click")
      assert click =~ "gf:copy-dismiss"
      assert click =~ "#copy-x"
    end
  end

  describe "table/1 details" do
    defp render_table(assigns) do
      ~H"""
      <.table
        id="things"
        rows={@rows}
        row_id={&"thing-#{&1.id}"}
        row_open={&(&1.id in @open)}
      >
        <:col :let={row} label="ID">{row.id}</:col>
        <:col :let={row} label="Name">{row.name}</:col>
        <:col label="Size">1</:col>
        <:action :if={@action?}>Edit</:action>
        <:details :let={row}>
          <p class="detail-text">Details of {row.name}</p>
        </:details>
      </.table>
      """
      |> rendered_to_string()
      |> LazyHTML.from_fragment()
    end

    @rows [%{id: 1, name: "One"}, %{id: 2, name: "Two"}, %{id: 3, name: "Three"}]

    test "only open rows get a details row, directly below them, spanning every column" do
      doc = render_table(%{rows: @rows, open: [2], action?: false})

      ids = doc |> LazyHTML.query("#things > tr") |> LazyHTML.attribute("id")
      assert ids == ["thing-1", "thing-2", "thing-2-details", "thing-3"]

      cell = LazyHTML.query(doc, "#thing-2-details > td")
      assert LazyHTML.attribute(cell, "colspan") == ["3"]
      assert LazyHTML.attribute(cell, "data-label") == [""]
      assert cell |> LazyHTML.query(".detail-text") |> LazyHTML.text() == "Details of Two"
    end

    test "the details cell also spans the actions column" do
      doc = render_table(%{rows: @rows, open: [1, 3], action?: true})

      for id <- ["thing-1-details", "thing-3-details"] do
        assert doc |> LazyHTML.query("##{id} > td") |> LazyHTML.attribute("colspan") == ["4"]
      end

      assert doc |> LazyHTML.query("#thing-2-details") |> Enum.empty?()
    end

    test "without row_open no details row renders" do
      assigns = %{rows: @rows}

      doc =
        ~H"""
        <.table id="things" rows={@rows} row_id={&"thing-#{&1.id}"}>
          <:col :let={row} label="ID">{row.id}</:col>
          <:details>never</:details>
        </.table>
        """
        |> rendered_to_string()
        |> LazyHTML.from_fragment()

      assert doc |> LazyHTML.query(".data-table-details") |> Enum.empty?()
    end

    test "row_open with a stream raises" do
      assigns = %{rows: LiveStream.new(:things, "0", @rows, [])}

      assert_raise ArgumentError, ~r/list rows only/, fn ->
        ~H"""
        <.table id="things" rows={@rows} row_open={fn _ -> true end}>
          <:col :let={{_id, row}} label="ID">{row.id}</:col>
          <:details>never</:details>
        </.table>
        """
        |> rendered_to_string()
      end
    end
  end
end
