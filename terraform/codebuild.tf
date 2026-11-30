# ---- 1. GitHub link (apply FIRST, then finish the handshake in the console) ----

resource "aws_codeconnections_connection" "github" {
  name          = "fitnessbuddy-github"
  provider_type = "GitHub"
}

# CODECONNECTIONS: "token" is only the connection ARN; GitHub tokens are vended at build time
resource "aws_codebuild_source_credential" "github" {
  auth_type   = "CODECONNECTIONS"
  server_type = "GITHUB"
  token       = aws_codeconnections_connection.github.arn
}


# ---- 2. The role the runner gets: push to one ECR repo, nothing else ----

data "aws_iam_policy_document" "codebuild_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["codebuild.amazonaws.com"]
    }
    # confused-deputy guard: only CodeBuild acting for THIS account may assume it
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.me.account_id]
    }
  }
}

data "aws_iam_policy_document" "ecr_push" {
  statement {
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"] # can't be scoped: it returns a registry login, not repo access
  }
  statement {
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:PutImage",
    ]
    resources = [aws_ecr_repository.app.arn]
  }
  statement {
    actions   = ["codeconnections:GetConnectionToken", "codeconnections:GetConnection"]
    resources = [aws_codeconnections_connection.github.arn]
  }
}

resource "aws_iam_role" "codebuild" {
  name               = "fitnessbuddy-codebuild"
  assume_role_policy = data.aws_iam_policy_document.codebuild_trust.json
}

resource "aws_iam_role_policy" "codebuild" {
  role   = aws_iam_role.codebuild.id
  policy = data.aws_iam_policy_document.ecr_push.json
}


# ---- 3. Runner project + webhook (apply AFTER the connection shows Available) ----

resource "aws_codebuild_project" "runner" {
  name         = "fitnessbuddy-runner" # runs-on: codebuild-fitnessbuddy-runner-${{ github.run_id }}-${{ github.run_attempt }}
  service_role = aws_iam_role.codebuild.arn

  source {
    type     = "GITHUB"
    location = "https://github.com/mohamedGhassam/fitnessbuddy.git"
  }

  artifacts {
    type = "NO_ARTIFACTS"
  }

  environment {
    type            = "ARM_CONTAINER"
    compute_type    = "BUILD_GENERAL1_SMALL" # arm1.small, the free-tier class
    image           = "aws/codebuild/amazonlinux-aarch64-standard:4.0"
    privileged_mode = true # docker build needs its own daemon; never run untrusted jobs here
  }

  logs_config {
    cloudwatch_logs {
      status = "DISABLED" # job logs live in GitHub Actions
    }
  }

  # credential: CodeBuild must reach GitHub at create time; role policy: first build needs it attached
  depends_on = [aws_codebuild_source_credential.github, aws_iam_role_policy.codebuild]
}

resource "aws_codebuild_webhook" "runner" {
  project_name = aws_codebuild_project.runner.name
  build_type   = "BUILD"
  filter_group {
    filter {
      type    = "EVENT"
      pattern = "WORKFLOW_JOB_QUEUED"
    }
  }
}
