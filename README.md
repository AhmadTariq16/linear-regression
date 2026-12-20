# Linear Regression Service: Training, Serving and Secure Container Delivery on AWS

An end-to-end example of taking a machine learning model from training to a
production-style container image. A scikit-learn linear regression model is trained on
sample data and served through a FastAPI REST API. The model itself is deliberately
simple, so the focus stays on the delivery pipeline around it: dependency management
with uv, a two-stage Docker build, automated tests, container vulnerability scanning
with Trivy, image publishing to Amazon ECR, and AWS infrastructure defined in Terraform.

## Project status

- **CI: complete.** Tests, image build, Trivy scanning and publishing to ECR all work.
- **CD: not implemented.** Nothing deploys or hosts the API; it runs locally only.
- **AWS resources are currently torn down** to avoid storage costs. The ECR repository,
  its lifecycle policy and the push policy were destroyed; the OIDC provider and IAM
  role remain (both free). While they are down, publishing is switched off: the
  repository variable `PUBLISH_TO_ECR` is unset, so `main` still tests, builds and
  scans the image but skips the push. To restore publishing, run `terraform apply` in
  `terraform/`, then set `PUBLISH_TO_ECR` to `true`.

## Features

- **Training job:** fits a linear regression model on `data/train.csv`, evaluates it on
  `data/test.csv` (R² and MSE), and saves a versioned model with its metrics.
- **Model API:** a FastAPI service that loads the latest trained model and returns
  predictions.
- **Container image:** a two-stage Docker build that uses uv to install dependencies
  and ships only the virtual environment and source code.
- **CI pipeline:** GitHub Actions runs the tests, builds the image, scans it with Trivy
  and pushes it to Amazon ECR. An equivalent Jenkinsfile is included.
- **Infrastructure as code:** Terraform defines the ECR repository and the IAM role that
  GitHub Actions assumes through OpenID Connect (OIDC), so no long-lived AWS keys are
  stored in CI.

## Repository layout

| Path | Contents |
| --- | --- |
| `src/linear_regression/training/train.py` | Training job (`train` command) |
| `src/linear_regression/serving/app.py` | FastAPI application (`serve` command) |
| `tests/` | Tests for the training job and the API |
| `data/` | Sample training and test data (columns `x` and `y`) |
| `Dockerfile` | Two-stage image build using uv |
| `docker-compose.yaml` | Runs training, then serving, locally in Docker |
| `.github/workflows/ci.yaml` | GitHub Actions pipeline |
| `Jenkinsfile` | Equivalent Jenkins pipeline |
| `terraform/` | ECR repository, GitHub OIDC provider and IAM role |

## Running locally

Requirements: Python 3.13 and [uv](https://docs.astral.sh/uv/).

```bash
uv sync           # create .venv and install dependencies from uv.lock
uv run train      # train a model and save it under models/
uv run serve      # start the API on http://localhost:8000
uv run pytest     # run the tests
```

Each training run writes `models/<version>/model.joblib` and
`models/<version>/metrics.json`, where `<version>` is a UTC timestamp, and records the
newest version in `models/latest.txt`. The API loads that version when it starts.

### With Docker Compose

```bash
docker compose up --build
```

The `train` service runs first and writes the model to `./models`. The `serve` service
starts once training has finished and exposes the API on port 8000.

Keep `--build`: without it, Compose reuses any image it built earlier, even if the
code has changed since.

## API

| Method | Endpoint | Description |
| --- | --- | --- |
| `GET` | `/health` | Liveness check. Returns `{"status": "ok"}`. |
| `GET` | `/ready` | Returns `{"status": "ok"}` when a model is loaded, otherwise 503. |
| `GET` | `/version` | Version of the loaded model, or `null`. |
| `POST` | `/predict` | Body `{"x": <number>}`. Returns `{"prediction": <number>}`, or 503 if no model is loaded. |

Example:

```bash
curl -X POST http://localhost:8000/predict -H "Content-Type: application/json" -d '{"x": 24}'
```

## Container image

The `Dockerfile` follows uv's Docker guidance:

1. **Builder stage:** copies a pinned uv binary from `ghcr.io/astral-sh/uv` and runs
   `uv sync --frozen --no-dev` to build `/app/.venv` from `uv.lock`.
2. **Final stage:** starts from `python:3.13-slim`, installs available Debian security
   updates, removes pip (the application runs from the uv-built virtual environment and
   does not need it), and copies in `/app/.venv` and `/app/src`.

The image does not contain a trained model (`models/` is in `.dockerignore`). Locally,
Docker Compose shares `./models` between the `train` and `serve` containers. A cloud
deployment would need to bake the model into the image or load it from storage.

## CI pipeline

The GitHub Actions workflow runs on every pull request and every push to `main`:

1. **Test:** installs dependencies with uv and runs `pytest`.
2. **Build:** builds the Docker image.
3. **Vulnerability report:** Trivy lists every HIGH and CRITICAL vulnerability in the
   image, including those with no fix released yet. This step never fails the build.
4. **Security gate:** Trivy fails the build if any HIGH or CRITICAL vulnerability has a
   fix available (`--ignore-unfixed`).
5. **Publish (push to `main` only, when `PUBLISH_TO_ECR` is `true`):** assumes the AWS
   role through OIDC, logs in to ECR and pushes the image tagged
   `sha-<short commit SHA>`.

On pull requests the image is built and scanned but not pushed, so security issues are
caught before merging. The `Jenkinsfile` mirrors the same test, build, scan and push
stages for a Jenkins agent that runs with an IAM instance profile.

## Infrastructure

The Terraform configuration in `terraform/` creates:

- an ECR repository `linear-regression` with immutable tags, scan on push, and a
  lifecycle policy that expires untagged images after 7 days and keeps the 20 most
  recent `sha-` tagged images;
- a GitHub Actions OIDC identity provider;
- the `github-actions-ecr-push` IAM role, which only the `main` branch of this
  repository can assume, with permission to push images to that repository.

The workflow reads the role ARN, region and repository name from the repository
variables `AWS_ROLE_ARN`, `AWS_REGION` and `ECR_REPOSITORY`. Publishing runs only when
the repository variable `PUBLISH_TO_ECR` is set to `true`.
