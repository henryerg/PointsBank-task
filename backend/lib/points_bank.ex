defmodule PointsBank do
  @moduledoc """
  The points bank domain: a modular monolith of bounded contexts.

  See `docs/architecture.md` for the contexts and the dependencies allowed
  between them. The `boundary` compiler checks those dependencies on every build.
  """

  # The exports are what the web layer may use.
  use Boundary,
    deps: [PointsBank.Repo],
    exports: [Health, Issuance, Ledger, Membership, Partners, Reporting]
end
