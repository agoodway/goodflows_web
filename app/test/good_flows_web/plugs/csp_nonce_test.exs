defmodule GoodFlowsWeb.Plugs.CSPNonceTest do
  use GoodFlowsWeb.ConnCase, async: true

  test "browser responses carry a nonce that matches the inline theme script", %{conn: conn} do
    conn = get(conn, ~p"/")

    [policy] = get_resp_header(conn, "content-security-policy")
    nonce = conn.assigns.csp_nonce

    assert policy =~ "script-src 'self' 'nonce-#{nonce}'"
    assert html_response(conn, 200) =~ ~s(nonce="#{nonce}")
  end

  test "images and videos may load from the object store, where evidence downloads redirect", %{
    conn: conn
  } do
    conn = get(conn, ~p"/")

    [policy] = get_resp_header(conn, "content-security-policy")

    assert policy =~ "img-src 'self' https://fake-object-store.invalid data: blob:;"
    assert policy =~ "media-src 'self' https://fake-object-store.invalid;"
  end

  test "pages may connect to the object store, where the editor uploads artifacts", %{conn: conn} do
    conn = get(conn, ~p"/")

    [policy] = get_resp_header(conn, "content-security-policy")

    assert policy =~ "connect-src 'self' https://fake-object-store.invalid;"
  end
end
