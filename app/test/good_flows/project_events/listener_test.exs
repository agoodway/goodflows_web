defmodule GoodFlows.ProjectEvents.ListenerTest do
  use ExUnit.Case, async: true

  alias GoodFlows.ProjectEvents.Listener

  test "keeps the Repo's connection keys, so the listener reaches the same database" do
    config = [
      hostname: "db.internal",
      port: 6543,
      username: "app",
      password: "secret",
      database: "good_flows",
      ssl: true,
      socket_options: [:inet6],
      connect_timeout: 5_000,
      pool_size: 10,
      telemetry_prefix: [:good_flows, :repo]
    ]

    assert Enum.sort(Listener.connection_options(config)) ==
             Enum.sort(
               hostname: "db.internal",
               port: 6543,
               username: "app",
               password: "secret",
               database: "good_flows",
               ssl: true,
               socket_options: [:inet6],
               connect_timeout: 5_000,
               auto_reconnect: true
             )
  end

  test "a listen URL overrides where to connect, keeping the Repo's other keys" do
    config = [
      hostname: "ep-x-pooler.neon.tech",
      username: "app",
      password: "secret",
      database: "good_flows",
      ssl: true,
      socket_options: [:inet6]
    ]

    assert Enum.sort(
             Listener.connection_options(config, "ecto://listener:pw@ep-x.neon.tech:5433/flows")
           ) ==
             Enum.sort(
               hostname: "ep-x.neon.tech",
               port: 5433,
               username: "listener",
               password: "pw",
               database: "flows",
               ssl: true,
               socket_options: [:inet6],
               auto_reconnect: true
             )
  end
end
