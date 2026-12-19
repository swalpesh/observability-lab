resource "aws_ecs_cluster" "this" {
  name = "${local.name}-cluster"
}

resource "aws_cloudwatch_log_group" "this" {
  name              = "/ecs/${local.name}"
  retention_in_days = 7
}

locals {
  repo = { for k, r in aws_ecr_repository.this : k => "${r.repository_url}:${var.image_tag}" }

  # Thanos's S3 settings. No keys: it uses the task role automatically.
  thanos_objstore = yamlencode({
    type = "S3"
    config = {
      bucket       = aws_s3_bucket.metrics.bucket
      endpoint     = "s3.${var.aws_region}.amazonaws.com"
      region       = var.aws_region
      aws_sdk_auth = true
    }
  })

  prometheus_disk = [{ sourceVolume = "prometheus-data", containerPath = "/prometheus", readOnly = false }]

  # The same loop as your Compose loadgen, but every container is on localhost now
  loadgen_script = <<-SH
    while true; do
      curl -s -o /dev/null -X POST http://localhost:8080/api/orders -H 'Content-Type: application/json' -d '{"item":"keyboard","quantity":1}'
      curl -s -o /dev/null http://localhost:8080/api/orders
      curl -s -o /dev/null http://localhost:8080/api/orders/missing-id
      sleep 0.5
    done
  SH

  containers = [
    {
      name        = "prometheus"
      image       = local.repo["prometheus"]
      essential   = true
      user        = "0" # root: the new EBS disk is owned by root (ECS allows max 10 containers, so no helper)
      stopTimeout = 60  # time to close its database cleanly
      mountPoints = local.prometheus_disk
    },
    {
      name      = "thanos-sidecar" # uploads each finished 2-hour block to S3
      image     = "quay.io/thanos/thanos:v0.35.1"
      essential = true
      user      = "0" # root, to read Prometheus's files on the same disk
      command = [
        "sidecar",
        "--tsdb.path=/prometheus",
        "--prometheus.url=http://localhost:9090",
        "--objstore.config=${local.thanos_objstore}",
        "--grpc-address=0.0.0.0:10901",
        "--http-address=0.0.0.0:10902",
      ]
      mountPoints = local.prometheus_disk
      dependsOn   = [{ containerName = "prometheus", condition = "START" }]
    },
    {
      name      = "thanos-store" # reads old blocks back from S3
      image     = "quay.io/thanos/thanos:v0.35.1"
      essential = true
      command = [
        "store",
        "--data-dir=/tmp/thanos-store",
        "--objstore.config=${local.thanos_objstore}",
        "--grpc-address=0.0.0.0:10905",
        "--http-address=0.0.0.0:10906",
      ]
    },
    {
      name      = "thanos-query" # one query endpoint for recent + old data; Grafana asks this
      image     = "quay.io/thanos/thanos:v0.35.1"
      essential = true
      command = [
        "query",
        "--http-address=0.0.0.0:10904",
        "--grpc-address=0.0.0.0:10903",
        "--endpoint=localhost:10901",
        "--endpoint=localhost:10905",
        "--query.replica-label=replica",
      ]
    },
    {
      name      = "alertmanager"
      image     = local.repo["alertmanager"]
      essential = true
      secrets   = [{ name = "SLACK_WEBHOOK_URL", valueFrom = "arn:aws:ssm:${var.aws_region}:${local.account_id}:parameter/observability-lab/slack-webhook-url" }]
    },
    {
      name      = "blackbox"
      image     = local.repo["blackbox"]
      essential = true
    },
    {
      name      = "loki"
      image     = local.repo["loki"]
      essential = true
      environment = [
        { name = "LOKI_S3_BUCKET", value = aws_s3_bucket.logs.bucket },
        { name = "AWS_REGION", value = var.aws_region },
      ]
    },
    {
      name      = "orders-api"
      image     = local.repo["orders-api"]
      essential = true
      environment = [
        { name = "PORT", value = "8080" },
        { name = "LOKI_URL", value = "http://localhost:3100" },
      ]
      healthCheck = {
        command     = ["CMD-SHELL", "wget -qO- http://localhost:8080/health || exit 1"]
        interval    = 15
        timeout     = 5
        retries     = 3
        startPeriod = 20
      }
      dependsOn = [{ containerName = "loki", condition = "START" }]
    },
    {
      name       = "loadgen"
      image      = "curlimages/curl:8.8.0"
      essential  = false
      entryPoint = ["/bin/sh", "-c"]
      command    = [local.loadgen_script]
      dependsOn  = [{ containerName = "orders-api", condition = "HEALTHY" }]
    },
    {
      name         = "grafana"
      image        = local.repo["grafana"]
      essential    = true
      portMappings = [{ containerPort = 3000, protocol = "tcp" }]
      environment = [
        { name = "GF_SECURITY_ADMIN_USER", value = "admin" },
        { name = "GF_SERVER_ROOT_URL", value = "http://${aws_lb.this.dns_name}" },
      ]
      secrets = [{ name = "GF_SECURITY_ADMIN_PASSWORD", valueFrom = "arn:aws:ssm:${var.aws_region}:${local.account_id}:parameter/observability-lab/grafana-admin-password" }]
    },
  ]
}

resource "aws_ecs_task_definition" "this" {
  family                   = local.name
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc" # all containers share one network: localhost
  cpu                      = 1024     # 1 vCPU
  memory                   = 3072     # 3 GB
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task.arn

  # ARM64 (AWS Graviton): matches your Apple Silicon Mac and costs less
  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "ARM64"
  }

  # EBS block storage for Prometheus (not EFS: Prometheus doesn't support network file systems).
  # The disk itself is created when the task starts; see volume_configuration below.
  volume {
    name                = "prometheus-data"
    configure_at_launch = true
  }

  container_definitions = jsonencode([
    for c in local.containers : merge(c, {
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.this.name
          awslogs-region        = var.aws_region
          awslogs-stream-prefix = c.name
        }
      }
    })
  ])
}

resource "aws_ecs_service" "this" {
  name                   = "${local.name}-service"
  cluster                = aws_ecs_cluster.this.id
  task_definition        = aws_ecs_task_definition.this.arn
  desired_count          = var.desired_count
  launch_type            = "FARGATE"
  platform_version       = "LATEST"
  enable_execute_command = true # lets you open a shell in a container (Phase 23)

  # One copy at a time: stop the old task before starting the new one
  deployment_minimum_healthy_percent = 0
  deployment_maximum_percent         = 100
  health_check_grace_period_seconds  = 180

  network_configuration {
    subnets          = aws_subnet.public[*].id
    security_groups  = [aws_security_group.task.id]
    assign_public_ip = true
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.grafana.arn
    container_name   = "grafana"
    container_port   = 3000
  }

  volume_configuration {
    name = "prometheus-data"
    managed_ebs_volume {
      role_arn         = aws_iam_role.ecs_infrastructure.arn
      size_in_gb       = 20
      volume_type      = "gp3"
      file_system_type = "ext4"
      encrypted        = true
    }
  }

  depends_on = [
    aws_lb_listener.http,
    aws_iam_role_policy_attachment.ecs_infrastructure,
    aws_iam_role_policy.execution_secrets,
  ]
}