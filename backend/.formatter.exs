[
  import_deps: [:ecto, :ecto_sql, :phoenix],
  # StreamData is a test-only dependency, so its rules cannot be imported in development.
  locals_without_parens: [all: :*, check: 1, check: 2, property: 1, property: 2],
  subdirectories: ["priv/*/migrations"],
  inputs: ["*.{ex,exs}", "{config,lib,test}/**/*.{ex,exs}", "priv/*/seeds.exs"]
]
