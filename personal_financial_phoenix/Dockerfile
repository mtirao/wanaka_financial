# syntax=docker/dockerfile:1

ARG ELIXIR_VERSION=1.20.5
ARG OTP_VERSION=29.2.1
ARG DEBIAN_VERSION=bookworm-20261218-slim

ARG BUILDER_IMAGE="hexpm/elixir:${ELIXIR_VERSION}-erlang-${OTP_VERSION}-debian-${DEBIAN_VERSION}"
ARG RUNNER_IMAGE="debian:${DEBIAN_VERSION}"

# Stage 1: compile dependencies & build Elixir release
FROM ${BUILDER_IMAGE} AS builder

RUN apt-get update -y && apt-get install -y --no-install-recommends \
    build-essential \
    git \
    ca-certificates \
    && apt-get clean && rm -f /var/lib/apt/lists/*_*

WORKDIR /app

RUN mix local.hex --force && mix local.rebar --force

ENV MIX_ENV="prod"

# 1) Fetch and compile dependencies first for maximum Docker layer caching
COPY mix.exs mix.lock ./
RUN mix deps.get --only $MIX_ENV
RUN mkdir config
COPY config/config.exs config/${MIX_ENV}.exs config/
RUN mix deps.compile

# 2) Compile application, build & digest LiveView assets, and assemble release
COPY priv priv
COPY lib lib
COPY assets assets
RUN mix compile --warnings-as-errors
RUN mix assets.setup && mix assets.deploy

COPY config/runtime.exs config/
COPY rel rel
RUN mix release

# Stage 2: minimal Debian Bookworm runtime image (~40 MB)
FROM ${RUNNER_IMAGE} AS runtime

RUN apt-get update -y && apt-get install -y --no-install-recommends \
    libstdc++6 \
    openssl \
    libncurses6 \
    locales \
    ca-certificates \
    && apt-get clean && rm -f /var/lib/apt/lists/*_*

RUN sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen && locale-gen

ENV LANG=en_US.UTF-8 \
    LANGUAGE=en_US:en \
    LC_ALL=en_US.UTF-8 \
    MIX_ENV="prod" \
    PORT=8080 \
    SESSION_SECURE_COOKIE=true \
    DB_POOL_SIZE=5 \
    PGSSLMODE=require

WORKDIR /app
RUN chown nobody /app

COPY --from=builder --chown=nobody:root /app/_build/prod/rel/personal_financial ./

USER nobody
EXPOSE 8080

CMD ["/app/bin/server"]
