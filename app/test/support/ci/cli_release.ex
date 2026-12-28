defmodule GoodFlows.CI.CliRelease do
  @moduledoc """
  Gets released goodflows CLIs from GitHub. An archive is unpacked only when
  it matches its published SHA-256.
  """

  alias GoodFlows.CI.Command

  @releases "https://github.com/agoodway/goodflows/releases/download"

  @again "run `mix minimum_cli.check` again"

  @doc """
  Unpacks the CLI of release `version` into the empty directory `dir` and
  returns its path.

  Options: `:cache`, a directory that keeps verified archives and their
  checksums; `:from`, the URL that has the releases; `:retry`, as in Req.
  """
  @spec fetch(String.t(), Path.t(), keyword()) :: {:ok, Path.t()} | {:error, String.t()}
  def fetch(version, dir, opts) do
    cache = Keyword.fetch!(opts, :cache)

    result =
      with {:ok, archive} <- cached(version, cache, opts),
           {:ok, cli} <- unpack(archive, dir),
           do: confirm_version(cli, version)

    with {:error, reason} <- result,
         do: {:error, "Could not get the goodflows #{version} release: #{reason}"}
  end

  @doc "The file name of release `version`'s archive for this machine."
  @spec archive_name(String.t()) :: String.t()
  def archive_name(version) do
    [arch | _] = :system_architecture |> :erlang.system_info() |> to_string() |> String.split("-")
    # Erlang says "arm" for Apple silicon in some builds.
    arch = if arch in ["arm", "arm64"], do: "aarch64", else: arch

    system =
      case :os.type() do
        {:unix, :darwin} -> "apple-darwin"
        {:unix, _linux} -> "unknown-linux-gnu"
      end

    "goodflows-v#{version}-#{arch}-#{system}.tar.gz"
  end

  defp cached(version, cache, opts) do
    archive = Path.join(cache, archive_name(version))

    with {:ok, body} <- File.read(archive),
         {:ok, checksum} <- File.read(archive <> ".sha256"),
         :ok <- verify(body, checksum) do
      {:ok, archive}
    else
      _missing_or_damaged -> download(version, archive, opts)
    end
  end

  defp download(version, archive, opts) do
    url = "#{Keyword.get(opts, :from, @releases)}/v#{version}/#{Path.basename(archive)}"

    with {:ok, body} <- get(url, opts),
         {:ok, checksum} <- get(url <> ".sha256", opts),
         :ok <- verify(body, checksum) do
      File.mkdir_p!(Path.dirname(archive))
      File.write!(archive, body)
      File.write!(archive <> ".sha256", checksum)
      {:ok, archive}
    end
  end

  defp get(url, opts) do
    case Req.get(url, raw: true, retry: Keyword.get(opts, :retry, :safe_transient)) do
      {:ok, %{status: 200, body: body}} ->
        {:ok, body}

      {:ok, %{status: 404}} ->
        {:error,
         "GET #{url} answered 404. Check that the version in " <>
           "app/lib/good_flows_web/minimum_cli_version.ex is a published goodflows release, " <>
           "and that the release has this file, then #{@again}."}

      {:ok, %{status: status}} ->
        {:error, "GET #{url} answered #{status}. #{check_connection(url)}"}

      {:error, error} ->
        {:error, "GET #{url} failed: #{Exception.message(error)}. #{check_connection(url)}"}
    end
  end

  defp check_connection(url),
    do: "Check that this machine can reach #{URI.parse(url).host}, then #{@again}."

  defp verify(body, checksum) do
    actual = :sha256 |> :crypto.hash(body) |> Base.encode16(case: :lower)

    case String.split(checksum) do
      [^actual | _name] ->
        :ok

      _other ->
        {:error,
         "the archive does not match its published SHA-256, so it was not used. Download it " <>
           "again: #{@again}. If it still does not match, the published release is damaged or " <>
           "was changed: check it with the goodflows maintainers."}
    end
  end

  defp unpack(archive, dir) do
    cli = Path.join(dir, "goodflows")
    options = [:compressed, cwd: to_charlist(dir), files: [~c"goodflows"]]

    with :ok <- :erl_tar.extract(to_charlist(archive), options),
         {:ok, %{type: :regular}} <- File.lstat(cli) do
      {:ok, cli}
    else
      problem ->
        {:error,
         "its archive holds no goodflows program (#{inspect(problem)}). #{wrong_release()}"}
    end
  end

  defp confirm_version(cli, version) do
    expected = "goodflows " <> version

    case Command.run(cli, ["--version"]) do
      {:ok, output} ->
        if String.trim(output) == expected,
          do: {:ok, cli},
          else: {:error, "its CLI says it is #{String.trim(output)}. #{wrong_release()}"}

      {:error, reason} ->
        {:error,
         "its CLI does not run on this machine: --version #{reason}\n\nRun the check on a " <>
           "machine that release supports, or fix what the output above names."}
    end
  end

  defp wrong_release do
    "The release was published wrong: check it with the goodflows maintainers, and that the " <>
      "version in app/lib/good_flows_web/minimum_cli_version.ex is the one you mean."
  end
end
