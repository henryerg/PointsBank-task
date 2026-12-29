defmodule PointsBank do
  @moduledoc """
  The points bank domain: a modular monolith of bounded contexts.

  See `docs/architecture.md` for the contexts and the dependencies allowed
  between them. The `boundary` compiler checks those dependencies on every build.
  """

  use Boundary, deps: [PointsBank.Repo], exports: [Health]
end
