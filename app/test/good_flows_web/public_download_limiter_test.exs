defmodule GoodFlowsWeb.PublicDownloadLimiterTest do
  use ExUnit.Case, async: true

  alias GoodFlowsWeb.PublicDownloadLimiter

  test "full windows fail closed for new IPs, existing budgets continue, expired windows free capacity" do
    clock = :atomics.new(1, [])

    server =
      start_supervised!(
        {PublicDownloadLimiter,
         name: nil, max: 2, window_seconds: 3, capacity: 2, now: fn -> :atomics.get(clock, 1) end}
      )

    assert :ok = PublicDownloadLimiter.check(:first, server)
    :atomics.put(clock, 1, 1500)
    assert :ok = PublicDownloadLimiter.check(:second, server)
    assert {:limited, 2} = PublicDownloadLimiter.check(:third, server)
    assert :ok = PublicDownloadLimiter.check(:first, server)
    assert {:limited, 2} = PublicDownloadLimiter.check(:first, server)
    :atomics.put(clock, 1, 3000)
    assert :ok = PublicDownloadLimiter.check(:third, server)
    assert {:limited, 2} = PublicDownloadLimiter.check(:first, server)
  end
end
