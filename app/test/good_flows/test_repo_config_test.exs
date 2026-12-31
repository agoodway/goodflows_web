defmodule GoodFlows.TestRepoConfigTest do
  @moduledoc """
  The test sandbox pool waits for a connection under CI load instead of
  dropping the checkout after DBConnection's default 50 ms queue target.
  """
  use ExUnit.Case, async: true

  test "the test repo waits up to 5 seconds for a connection" do
    config = Application.get_env(:good_flows, GoodFlows.Repo)

    assert config[:pool] == Ecto.Adapters.SQL.Sandbox
    assert {config[:queue_target], config[:queue_interval]} == {5000, 10_000}

    assert {5000, 10_000} ==
             {GoodFlows.Repo.config()[:queue_target], GoodFlows.Repo.config()[:queue_interval]}
  end
end
