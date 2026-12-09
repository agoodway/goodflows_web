defmodule GoodFlows.Repo.Migrations.CreateRankThroughRenumbers do
  @moduledoc """
  Creates `stored_change_rank_through_renumbers(start, lo, hi, old_ranks,
  new_ranks ORDER BY id)`, the aggregate that maps a `sort=rank` cursor's
  rank through the renumberings recorded after it. Each renumbering in
  order moves a rank inside its window (lo, hi) to the new rank of the last
  change of its run at or before it, or to lo when none is; other ranks
  stay. The first row starts from `start`, and no rows gives NULL.

  As an aggregate, the mapping reads each renumbering once, in one scan,
  whatever plan the planner picks for it.
  """
  use Ecto.Migration

  def up do
    execute """
    CREATE FUNCTION stored_change_rank_through_renumber(
      rank bigint, start bigint, lo bigint, hi bigint, old_ranks bigint[], new_ranks bigint[]
    ) RETURNS bigint LANGUAGE sql IMMUTABLE AS $$
      SELECT CASE
        WHEN r > lo AND r < hi THEN coalesce(
          new_ranks[(SELECT count(*) FROM unnest(old_ranks) o WHERE o <= r)],
          lo)
        ELSE r END
      FROM (SELECT coalesce(rank, start) AS r) s
    $$
    """

    execute """
    CREATE AGGREGATE stored_change_rank_through_renumbers(bigint, bigint, bigint, bigint[], bigint[]) (
      SFUNC = stored_change_rank_through_renumber,
      STYPE = bigint
    )
    """
  end

  def down do
    execute "DROP AGGREGATE stored_change_rank_through_renumbers(bigint, bigint, bigint, bigint[], bigint[])"

    execute "DROP FUNCTION stored_change_rank_through_renumber(bigint, bigint, bigint, bigint, bigint[], bigint[])"
  end
end
