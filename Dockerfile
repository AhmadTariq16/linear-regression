FROM python:3.13-slim AS builder
RUN pip install uv
WORKDIR /app
COPY pyproject.toml uv.lock ./
RUN uv sync --no-install-project --frozen --no-dev
ENV PATH="/app/.venv/bin:$PATH"
COPY src/ src/
COPY README.md ./
RUN uv sync --frozen --no-dev

FROM python:3.13-slim
# Install the Debian security fixes released since the base image was built,
# and upgrade pip: the pip in the base image bundles old copies of urllib3 and
# msgpack inside itself, which Trivy flags. Newer pip bundles fixed versions.
RUN apt-get update \
    && apt-get upgrade -y \
    && rm -rf /var/lib/apt/lists/* \
    && python -m pip install --no-cache-dir --upgrade pip
WORKDIR /app
COPY --from=builder /app/.venv /app/.venv
COPY --from=builder /app/src /app/src
ENV PATH="/app/.venv/bin:$PATH"
