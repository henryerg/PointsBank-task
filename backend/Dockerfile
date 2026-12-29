# The build and runtime stages must use the same Debian release: the Erlang
# runtime compiled in one is executed in the other.
ARG ELIXIR_IMAGE=hexpm/elixir:1.20.5-erlang-28.5.0.11-debian-trixie-20261218-slim
ARG RUNTIME_IMAGE=debian:trixie-20261218-slim

FROM ${ELIXIR_IMAGE} AS base
RUN apt-get update \
  && apt-get install -y --no-install-recommends ca-certificates curl \
  && rm -rf /var/lib/apt/lists/*
ENV LANG=C.UTF-8 MIX_HOME=/opt/mix HEX_HOME=/opt/hex
RUN mix local.hex --force && mix local.rebar --force
WORKDIR /app

# Source code is bind-mounted. The user matches the host user so that generated
# files are not owned by root.
FROM base AS dev
ARG HOST_UID=1000
ARG HOST_GID=1000
RUN mkdir -p deps _build "$HEX_HOME" && chown -R ${HOST_UID}:${HOST_GID} /app "$MIX_HOME" "$HEX_HOME"
ENV HOME=/tmp
USER ${HOST_UID}:${HOST_GID}
EXPOSE 4000
CMD ["mix", "phx.server"]

FROM base AS build
ENV MIX_ENV=prod
COPY mix.exs mix.lock ./
RUN mix deps.get --only prod --check-locked
COPY config/config.exs config/prod.exs config/
RUN mix deps.compile
COPY lib lib
COPY priv priv
RUN mix compile --warnings-as-errors
COPY config/runtime.exs config/
RUN mix release

FROM ${RUNTIME_IMAGE} AS runtime
RUN apt-get update \
  && apt-get install -y --no-install-recommends ca-certificates curl libncurses6 libstdc++6 openssl \
  && rm -rf /var/lib/apt/lists/* \
  && useradd --system --uid 10001 --home-dir /app points_bank
ENV LANG=C.UTF-8 PHX_SERVER=true
WORKDIR /app
COPY --from=build --chown=points_bank /app/_build/prod/rel/points_bank ./
USER points_bank
EXPOSE 4000
CMD ["bin/points_bank", "start"]
