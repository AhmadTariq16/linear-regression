FROM python:3.13-slim AS builder
# Copy the uv binary from uv's official image, as uv's Docker guide shows,
# instead of installing it with pip. Pinned so builds are repeatable.
COPY --from=ghcr.io/astral-sh/uv:0.14.0 /uv /uvx /bin/
WORKDIR /app
COPY pyproject.toml uv.lock ./
RUN uv sync --no-install-project --frozen --no-dev
ENV PATH="/app/.venv/bin:$PATH"
COPY src/ src/
COPY README.md ./
RUN uv sync --frozen --no-dev

FROM python:3.13-slim
# Install the Debian security fixes released since the base image was built,
# and remove pip: the app runs from /app/.venv, which uv built, so nothing
# here uses pip.
RUN apt-get update \
    && apt-get upgrade -y \
    && rm -rf /var/lib/apt/lists/* \
    && python -m pip uninstall -y pip
WORKDIR /app
COPY --from=builder /app/.venv /app/.venv
COPY --from=builder /app/src /app/src
ENV PATH="/app/.venv/bin:$PATH"
