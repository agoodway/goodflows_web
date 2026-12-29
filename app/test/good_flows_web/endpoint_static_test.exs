defmodule GoodFlowsWeb.EndpointStaticTest do
  use GoodFlowsWeb.ConnCase, async: true

  test "serves a favicon under its digested name", %{conn: conn} do
    name = "favicon-#{Base.encode16(:crypto.strong_rand_bytes(16), case: :lower)}.svg"
    path = Application.app_dir(:good_flows, ["priv/static/", name])
    File.write!(path, "<svg/>")
    on_exit(fn -> File.rm!(path) end)

    assert conn |> get("/#{name}?vsn=d") |> response(200) == "<svg/>"
  end
end
