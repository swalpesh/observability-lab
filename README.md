# Cloud-Native Observability Platform

**A production-style monitoring, logging and alerting platform for a Node.js microservice, deployed to AWS ECS Fargate with Terraform and shipped by a keyless GitHub Actions pipeline.**

![Node.js](https://img.shields.io/badge/Node.js-20-339933?logo=node.js&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-Compose-2496ED?logo=docker&logoColor=white)
![Prometheus](https://img.shields.io/badge/Prometheus-2.53-E6522C?logo=prometheus&logoColor=white)
![Grafana](https://img.shields.io/badge/Grafana-11-F46800?logo=grafana&logoColor=white)
![Loki](https://img.shields.io/badge/Loki-3.1-F2CC0C?logo=grafana&logoColor=black)
![Thanos](https://img.shields.io/badge/Thanos-0.35-6D41A1)
![Terraform](https://img.shields.io/badge/Terraform-1.10+-7B42BC?logo=terraform&logoColor=white)
![AWS](https://img.shields.io/badge/AWS-ECS%20%7C%20ECR%20%7C%20S3%20%7C%20ALB-FF9900?logo=amazonaws&logoColor=white)
![GitHub Actions](https://img.shields.io/badge/CI%2FCD-GitHub%20Actions-2088FF?logo=githubactions&logoColor=white)

![Grafana dashboard running on AWS ECS](docs/images/grafana-ecs.png)
*The Orders API dashboard served from AWS ECS Fargate through an Application Load Balancer: p95 latency, requests per second by route and status, uptime, error rate and live error logs from Loki.*

---

## Table of contents

1. [What this project is](#what-this-project-is)
2. [Highlights](#highlights)
3. [Architecture](#architecture)
4. [Tech stack](#tech-stack)
5. [The application: Orders API](#the-application-orders-api)
6. [Observability in detail](#observability-in-detail)
7. [Three deployment stages](#three-deployment-stages)
8. [CI/CD pipeline](#cicd-pipeline)
9. [Security](#security)
10. [Repository structure](#repository-structure)
11. [Run it yourself](#run-it-yourself)
12. [Screenshots](#screenshots)
13. [Challenges I solved](#challenges-i-solved)
14. [Cost and teardown](#cost-and-teardown)
15. [What I would add next](#what-i-would-add-next)
16. [Author](#author)

---

## What this project is

When a service runs in production, engineers need to answer three questions at any moment: **Is it up? Is it fast? Is it failing?** Observability is the practice of making a system answer those questions on its own, through **metrics**, **logs** and **alerts**.

This project builds that capability end to end, around a small REST API for orders:

- The API is **instrumented** to report request rate, error rate and latency (the RED method), and writes structured JSON logs.
- **Prometheus** collects the metrics, evaluates alert rules, and **Alertmanager** sends alerts to **Slack**.
- **Loki** stores the logs, and **Grafana** shows metrics and logs together on a dashboard that is defined as code.
- **Blackbox Exporter** runs uptime checks from the outside, the way a user would see the service.
- **Thanos** ships metric history to **Amazon S3**, so history survives even when the compute is destroyed and rebuilt.

I then took the same system through three environments: a laptop, a single cloud server, and a managed container platform (AWS ECS Fargate). All infrastructure is Terraform, and every push to `main` is tested and deployed by GitHub Actions with **no stored AWS keys**.

A built-in **chaos switch** lets me break the service on purpose (raise the error rate or add latency) and watch the whole chain react: graphs turn red, the alert fires in Slack, and it resolves when the fault is removed.

---

## Highlights

- **10-container observability stack** on **ECS Fargate (ARM64 / Graviton)**, fronted by an **Application Load Balancer**, fully defined in **Terraform**.
- **Long-term metrics in S3** with Thanos (sidecar, store and query). Graphs from before a full rebuild are still visible afterwards.
- **Logs in S3** with Loki, 30-day retention; metrics bucket lifecycle at 90 days.
- **RED metrics** with `prom-client` (counter + histogram), route-level labels designed to avoid label-cardinality problems.
- **4 alert rules** (service down, endpoint down, error rate > 5 %, p95 latency > 500 ms) delivered to Slack, with FIRING and RESOLVED messages.
- **Dashboards and data sources provisioned as code**: Grafana comes up fully configured, with no clicking.
- **CI** on every push and pull request: unit tests, `promtool` and `amtool` config validation, Compose validation, Docker build.
- **CD with GitHub OIDC**: GitHub Actions assumes a narrowly scoped IAM role (push to 6 ECR repos, update 1 ECS service). No long-lived credentials exist anywhere.
- **Secrets in SSM Parameter Store** (SecureString), injected at container start. Never in Git, images or Terraform state.
- **Remote Terraform state** in a versioned, encrypted S3 bucket with native state locking.

---

## Architecture

### Final architecture: AWS ECS Fargate

```mermaid
flowchart LR
    user([Browser]) -->|HTTP :80, my IP only| alb[Application Load Balancer]
    gh[GitHub Actions] -->|OIDC role: push images| ecr[(Amazon ECR<br/>6 repositories)]
    gh -->|force new deployment| ecs

    subgraph aws[AWS us-east-1 - VPC 10.1.0.0/16, 2 public subnets]
        alb -->|:3000| ecs
        subgraph ecs[ECS Fargate task - ARM64 - 10 containers share localhost]
            api[orders-api :8080]
            lg[loadgen]
            prom[Prometheus :9090]
            side[Thanos sidecar]
            store[Thanos store]
            query[Thanos query :10904]
            am[Alertmanager :9093]
            loki[Loki :3100]
            graf[Grafana :3000]
            bb[Blackbox :9115]
        end
        ebs[(EBS volume<br/>Prometheus TSDB)]
        s3m[(S3 metrics bucket)]
        s3l[(S3 logs bucket)]
        ssm[(SSM Parameter Store<br/>Slack URL, Grafana password)]
        cw[(CloudWatch Logs)]
    end

    ecr -.image pull.-> ecs
    prom --- ebs
    side -->|2-hour blocks| s3m
    store -->|reads history| s3m
    loki --> s3l
    ssm -.secrets at start.-> ecs
    ecs -.container stdout.-> cw
    am -->|webhook| slack([Slack #alerts])
```

**How a data point travels:**

1. `loadgen` sends steady traffic to `orders-api`. Every request updates the request counter and latency histogram, and writes a JSON log line.
2. Prometheus scrapes `orders-api`, itself, Alertmanager, Loki, Thanos and Blackbox every 15 seconds and stores samples on an EBS volume.
3. Every 2 hours Prometheus completes a block; the **Thanos sidecar** uploads it to S3.
4. **Thanos Query** merges recent data (from the sidecar) with history (from **Thanos Store**, which reads S3). Grafana queries Thanos Query, so it sees one seamless timeline.
5. Logs are pushed to **Loki** (stored in S3) and shown in the dashboard's Error Logs panel.
6. Prometheus evaluates alert rules and sends firing alerts to **Alertmanager**, which posts to **Slack**.

### Local architecture: Docker Compose

```mermaid
flowchart LR
    lg[loadgen] --> api[orders-api :8080]
    prom[Prometheus :9090] -->|scrape /metrics| api
    prom -->|probe via| bb[Blackbox :9115]
    bb -->|HTTP checks| api
    bb -->|HTTP checks| graf
    api -->|push logs| loki[Loki :3100]
    prom -->|alerts| am[Alertmanager :9093]
    am -->|webhook| slack([Slack])
    graf[Grafana :3000] -->|PromQL| prom
    graf -->|LogQL| loki
```

---

## Tech stack

| Area | Tools |
|---|---|
| Application | Node.js 20, Express, `prom-client`, `pino` + `pino-loki`, `node:test` + `supertest` |
| Containers | Docker, Docker Compose, multi-arch builds (`linux/arm64`) |
| Metrics | Prometheus 2.53, PromQL, recording of RED metrics, Blackbox Exporter |
| Long-term storage | Thanos 0.35 (sidecar, store, query) on Amazon S3 |
| Logs | Grafana Loki 3.1 (S3 backend in the cloud), LogQL |
| Visualisation | Grafana 11, provisioned data sources and dashboards |
| Alerting | Prometheus alert rules, Alertmanager 0.27, Slack incoming webhooks |
| Infrastructure as Code | Terraform (S3 remote state, `use_lockfile` locking, `for_each`, `cidrsubnet`) |
| AWS | ECS Fargate (ARM64), ECR, ALB, VPC, EBS (ECS-managed volumes), S3, IAM, SSM Parameter Store, CloudWatch Logs, ECS Exec, EC2 + Systems Manager (stage 2) |
| CI/CD | GitHub Actions, OIDC federation to AWS, native ARM runners (`ubuntu-24.04-arm`) |

---

## The application: Orders API

A small Express service that stores orders in memory. It exists to produce realistic traffic, errors and latency for the platform to observe.

| Method | Endpoint | Purpose |
|---|---|---|
| `GET` | `/health` | Liveness check (used by Blackbox, the ALB and ECS health checks) |
| `GET` | `/metrics` | Prometheus metrics endpoint |
| `GET` | `/api/orders` | List the latest orders |
| `POST` | `/api/orders` | Create an order: `{"item":"keyboard","quantity":1}` |
| `GET` | `/api/orders/:id` | Get one order (404 if missing) |
| `GET` | `/admin/chaos` | Show the current fault-injection settings |
| `POST` | `/admin/chaos` | Inject faults: `{"errorRate":0.5}` or `{"extraLatencyMs":800}` |

Every API call waits 10–80 ms to simulate a database. By default 1 % of requests fail, so the dashboards always show some realistic noise.

**Metrics exposed:**

| Metric | Type | Labels | Answers |
|---|---|---|---|
| `http_requests_total` | Counter | `method`, `route`, `status` | How much traffic? How many errors? |
| `http_request_duration_seconds` | Histogram | `method`, `route`, `status` | How slow are the slowest 5 % of requests? |
| `orders_created_total` | Counter | none | Business metric: orders created |
| Default Node.js metrics | Various | none | CPU, memory, event-loop lag, GC |

The `route` label uses the **route pattern** (`/api/orders/:id`), never the real URL. Using real IDs would create a new time series per order and overload Prometheus (high label cardinality).

---

## Observability in detail

### Dashboard (Grafana, provisioned as code)

| Panel | Query (simplified) |
|---|---|
| p95 latency | `histogram_quantile(0.95, sum by (le) (rate(http_request_duration_seconds_bucket{route=~"/api/.*"}[5m])))` |
| Requests per second | `sum by (route, status) (rate(http_requests_total{route=~"/api/.*"}[1m]))` |
| App status | `up{job="orders-api"}` shown as UP / DOWN |
| Error rate | 5xx requests ÷ all API requests |
| Error logs | LogQL: `{app="orders-api", level="error"}` |

The dashboard JSON lives in `grafana/dashboards/`, and data sources in provisioning files. A fresh Grafana container starts with everything already set up.

### Alert rules

| Alert | Condition | For | Severity |
|---|---|---|---|
| `OrdersApiDown` | Prometheus cannot scrape the API | 1 m | critical |
| `EndpointDown` | A Blackbox uptime probe fails | 1 m | critical |
| `OrdersApiHighErrorRate` | More than 5 % of API requests return 5xx | 2 m | warning |
| `OrdersApiHighLatency` | p95 latency above 500 ms | 2 m | warning |

The `for:` wait stops brief spikes from paging anyone. Alertmanager groups alerts, sends a **FIRING** message to Slack, and a **RESOLVED** message when the condition clears.

### Uptime checks (Blackbox Exporter)

Blackbox probes `orders-api /health` and `grafana /api/health` over HTTP and reports `probe_success`, status code and per-phase timings (DNS, connect, processing, transfer). This catches failures that internal metrics can miss.

### Long-term history (Thanos + S3)

Prometheus keeps only 24 hours locally. The Thanos sidecar uploads each completed 2-hour block to S3, and Thanos Store serves it back. I verified this by scaling the ECS service to **0 tasks** (deleting the task and its disk) and back to **1**: graphs from before the rebuild were still there.

---

## Three deployment stages

I built the platform in three stages, each closer to how real teams run production.

### Stage 1: Local (Docker Compose)

Seven containers on a Mac: `orders-api`, `loadgen`, Prometheus, Alertmanager, Grafana, Loki, Blackbox. Services find each other by name on the Compose network (`http://orders-api:8080`).

### Stage 2: Single server on AWS (EC2 + Terraform)

- Terraform builds a VPC, public subnet, internet gateway, and a security group that opens only Grafana's port **to my IP**.
- An EC2 instance boots with `user_data` that installs Docker, clones this repository, reads secrets from SSM Parameter Store and runs `docker compose up`.
- No SSH: shell access and deploys go through **AWS Systems Manager Session Manager**, so no port 22 and no key pairs.
- GitHub Actions deploys by sending a `git pull && docker compose up` command through SSM, authenticated with OIDC.

![Grafana on EC2](docs/images/grafana-ec2.png)

### Stage 3: Managed containers (ECS Fargate + ECR + S3)

- `bootstrap/` creates the Terraform **state bucket** (versioned, encrypted, public access blocked, `prevent_destroy`).
- `infra-ecs/` creates the VPC and subnets, ALB, 6 ECR repositories, S3 buckets for metrics and logs, IAM roles, CloudWatch log group, ECS cluster, task definition and service.
- One Fargate task (ARM64) runs **10 containers** that talk over `localhost`. Prometheus stores its database on an **ECS-managed EBS volume**, because Prometheus needs a real block device (network file systems like EFS are not supported).
- Cloud-specific configs live in `ecs/` (Prometheus with `localhost` targets and external labels for Thanos, Loki with an S3 backend, Grafana pointing at Thanos Query, Alertmanager reading the Slack URL from an injected secret).
- `scripts/push-images.sh` builds all 6 custom images for `linux/arm64` and pushes them to ECR.
- **ECS Exec** gives a shell inside a running container, through IAM, with no open ports.

| | Stage 1: Local | Stage 2: EC2 | Stage 3: ECS Fargate |
|---|---|---|---|
| Where it runs | My laptop | One VM | AWS-managed containers |
| Servers to patch | n/a | 1 | 0 |
| Entry point | `localhost` | Instance public IP | Load balancer DNS |
| Metric history after rebuild | Lost | Lost | **Kept (S3 via Thanos)** |
| Logs storage | Local volume | Instance disk | **S3** |
| Deploy method | `docker compose up` | SSM command, `git pull` | **Build → ECR → rolling ECS deploy** |

---

## CI/CD pipeline

```mermaid
flowchart LR
    push[git push to main] --> ci[CI workflow]
    ci --> t1[Unit tests<br/>npm test]
    ci --> t2[promtool check config<br/>+ alert rules]
    ci --> t3[amtool check-config]
    ci --> t4[docker compose config<br/>+ image build]
    t1 & t2 & t3 & t4 -->|all green| cd[Deploy to AWS workflow]
    cd --> oidc[Assume IAM role via OIDC]
    oidc --> build[Build 6 ARM64 images<br/>on ubuntu-24.04-arm]
    build --> pushecr[Push to ECR]
    pushecr --> roll[aws ecs update-service<br/>--force-new-deployment]
    roll --> wait[Wait until service is stable]
```

- **`.github/workflows/ci.yml`** runs on every push and pull request.
- **`.github/workflows/deploy.yml`** runs only after CI succeeds on `main` (or manually). It is an **immutable deployment**: the running task is never changed; ECS replaces it with a new task on the new images.
- Images are built on GitHub's native **ARM64 runner**, so there is no slow emulation.

![GitHub Actions runs](docs/images/github-actions.png)

---

## Security

| Concern | How it's handled |
|---|---|
| AWS credentials in CI | **None stored.** GitHub OIDC tokens are exchanged for short-lived credentials. The role's trust policy accepts only this repository's `main` branch. |
| CI permissions | Least privilege: push to the 6 project ECR repositories and update/describe the one ECS service. |
| Application secrets | Slack webhook URL and Grafana admin password are **SSM SecureStrings**, injected by the ECS execution role at start. They are never in Git, images or Terraform state. |
| Network exposure | The load balancer accepts traffic only from my IP. Tasks accept traffic only from the load balancer's security group. |
| Shell access | ECS Exec and SSM Session Manager (IAM-authenticated, audited). No SSH keys, no port 22. |
| Data at rest | S3 buckets encrypted, public access blocked. Terraform state bucket versioned. |
| Repository hygiene | `.gitignore` excludes `terraform.tfvars`, `*.tfstate`, `.terraform/`, `.env` and the local Slack webhook file. |

---

## Repository structure

```text
observability-lab/
├── app/                         # Orders API (Node.js + Express)
│   ├── src/
│   │   ├── app.js               # routes, metrics middleware, chaos switch
│   │   ├── metrics.js           # prom-client counter + histogram
│   │   ├── logger.js            # pino logger, ships logs to Loki
│   │   └── server.js            # starts the HTTP server on :8080
│   ├── test/app.test.js         # node:test + supertest
│   ├── Dockerfile
│   └── package.json
├── prometheus/
│   ├── prometheus.yml           # local scrape config
│   └── rules/alerts.yml         # 4 alert rules (shared by every stage)
├── alertmanager/alertmanager.yml
├── grafana/
│   ├── provisioning/            # data sources + dashboard provider
│   └── dashboards/orders-api.json
├── loki/loki.yml
├── blackbox/blackbox.yml
├── docker-compose.yml           # Stage 1: the whole stack locally
├── infra/                       # Stage 2: Terraform for EC2 + SSM
├── bootstrap/main.tf            # Stage 3: Terraform state bucket
├── infra-ecs/                   # Stage 3: Terraform for ECS, ALB, ECR, S3, IAM, OIDC
│   ├── versions.tf  variables.tf  network.tf  alb.tf
│   ├── ecr.tf  s3.tf  iam.tf  ecs.tf  github.tf  outputs.tf
├── ecs/                         # Stage 3: cloud versions of each config + Dockerfiles
│   ├── prometheus/  alertmanager/  loki/  grafana/  blackbox/
├── scripts/push-images.sh       # build ARM64 images and push to ECR
├── docs/images/                 # screenshots used in this README
└── .github/workflows/
    ├── ci.yml
    └── deploy.yml
```

---

## Run it yourself

### Prerequisites

- Docker Desktop, Node.js 20, Git
- For the cloud stages: an AWS account, AWS CLI v2, Terraform 1.10 or later, the Session Manager plugin, and a Slack incoming webhook

### Stage 1: Local

```bash
git clone https://github.com/swalpesh/observability-lab.git
cd observability-lab

# Slack webhook for Alertmanager (this file is git-ignored)
printf '%s' 'https://hooks.slack.com/services/XXX/YYY/ZZZ' > alertmanager/slack_webhook_url

docker compose up -d --build
```

| Service | URL |
|---|---|
| Grafana (admin / admin) | http://localhost:3000 |
| Prometheus | http://localhost:9090 |
| Alertmanager | http://localhost:9093 |
| Orders API | http://localhost:8080/api/orders |

**Try the chaos test:**

```bash
# Make 50 % of requests fail. After about 2 minutes the alert fires in Slack.
curl -X POST localhost:8080/admin/chaos -H 'Content-Type: application/json' -d '{"errorRate":0.5}'

# Back to normal. Slack receives RESOLVED.
curl -X POST localhost:8080/admin/chaos -H 'Content-Type: application/json' -d '{"errorRate":0.01}'
```

### Stage 3: AWS ECS

```bash
# 1. One time: the Terraform state bucket
cd bootstrap && terraform init && terraform apply && cd ..

# 2. Secrets (one time)
aws ssm put-parameter --name /observability-lab/slack-webhook-url --type SecureString --value 'https://hooks.slack.com/...'
aws ssm put-parameter --name /observability-lab/grafana-admin-password --type SecureString --value 'choose-a-strong-password'

# 3. Infrastructure: repositories first, then images, then everything else
cd infra-ecs
# create terraform.tfvars with my_ip, github_repo and github_repo_with_ids (git-ignored)
terraform init
terraform apply -target=aws_ecr_repository.this
../scripts/push-images.sh
terraform apply

# 4. Open Grafana
terraform output -raw grafana_url
```

After this, every push to `main` deploys automatically through GitHub Actions.

---

## Screenshots

**Chaos test: error rate jumps to 24 % on the local stack**
![Grafana during a chaos test](docs/images/grafana-chaos-test.png)

**Prometheus: the error-rate alert firing**
![Prometheus alert firing](docs/images/prometheus-alert-firing.png)

**Slack: FIRING and RESOLVED notifications from Alertmanager**
![Slack alerts](docs/images/slack-alerts.png)

**Blackbox uptime probes reporting success**
![Blackbox probes](docs/images/prometheus-blackbox-probes.png)

**Amazon ECR: the six project images**
![ECR repositories](docs/images/ecr-repositories.png)

**An ARM64 image in ECR, built by the pipeline**
![ECR ARM64 image](docs/images/ecr-arm64-image.png)

---

## Challenges I solved

Real problems I hit while building this, and how I fixed them:

| Problem | Cause | Fix |
|---|---|---|
| GitHub Actions: `Not authorized to perform sts:AssumeRoleWithWebIdentity` | GitHub now sends an **ID-based OIDC subject** (`repo:owner@id/repo@id:ref:...`), which didn't match the trust policy | Printed the token's `sub` claim in a debug step, then made the trust condition accept both the name-based and ID-based formats |
| ECS: `ClientException: Too many containers` | ECS allows at most **10 containers per task**; the design had 11 (including a one-time permissions helper) | Removed the helper and ran Prometheus and the Thanos sidecar with permission to write to the new EBS volume |
| Loki crashed with `unable to parse variable name` | With `-config.expand-env=true`, Loki expands `${...}` **even inside comments** | Removed the placeholder from the comment; added a check to the troubleshooting notes |
| EC2 instance replaced on every `terraform apply` | The AMI data source returned a newer Amazon Linux image | `lifecycle { ignore_changes = [ami] }` |
| `terraform apply` rejected the instance type | The AWS Free plan only allows certain instance types | Made `instance_type` a variable and chose an eligible type |
| Deploy step timed out waiting on SSM | The built-in waiter gave up before `docker compose` finished | Replaced it with a polling loop with a clear time limit |
| Risk of `exec format error` on Fargate | Images built on one CPU type (Apple Silicon) fail on another | Standardised on **ARM64** everywhere: `--platform linux/arm64`, Fargate `ARM64` and ARM GitHub runners |

---

## Cost and teardown

The stack is designed to be created and destroyed in minutes, so it costs very little to keep as a portfolio project.

```bash
cd infra-ecs && terraform destroy
```

This removes the service, load balancer, network, IAM roles, ECR images and data buckets. Rebuilding takes the three `apply` steps above. While running, the main costs are the Fargate task and the load balancer (a few dollars per day).

---

## What I would add next

- HTTPS with AWS Certificate Manager and a custom domain
- Private subnets with VPC endpoints instead of public task IPs
- Split components into separate ECS services for independent scaling and zero-downtime deploys
- Commit-SHA image tags with a new task-definition revision per deploy
- Two Prometheus replicas for high availability (Thanos deduplicates)
- Distributed tracing with OpenTelemetry and Grafana Tempo
- SLOs and multi-window burn-rate alerts

---

## Author

**Swalpesh Kotalwar**
M.S. Computer Science, Cleveland State University · AWS Certified Solutions Architect – Associate

[LinkedIn](https://www.linkedin.com/in/swalpesh-kotalwar/) · [GitHub](https://github.com/swalpesh)
