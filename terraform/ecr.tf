resource "aws_ecr_repository" "app" {
  name                 = "fitnessbuddy"
  image_tag_mutability = "IMMUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }
}


resource "aws_ecr_lifecycle_policy" "keep10" {
  repository = aws_ecr_repository.app.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep the last 10 images"
      selection    = { tagStatus = "any", countType = "imageCountMoreThan", countNumber = 10 }
      action       = { type = "expire" }
    }]
  })
}


data "aws_iam_policy_document" "ecr_pull" {
  statement {
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }
  statement {
    actions   = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer", "ecr:BatchCheckLayerAvailability"]
    resources = [aws_ecr_repository.app.arn]
  }
}


resource "aws_iam_role_policy" "ecr_pull" {
  for_each = aws_iam_role.node
  role     = each.value.id
  policy   = data.aws_iam_policy_document.ecr_pull.json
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
}


# CI push identity (option C): GitHub Actions pushes images with this user's key while the
# CodeBuild quota is 0. No aws_iam_access_key here: its secret would land in state.
# Make the key with `aws iam create-access-key --user-name fitnessbuddy-ci-push`.
resource "aws_iam_user" "ci_push" {
  name = "fitnessbuddy-ci-push"
}

resource "aws_iam_user_policy" "ci_push" {
  user   = aws_iam_user.ci_push.name
  policy = data.aws_iam_policy_document.ecr_push.json
}


output "ecr_url" {
  value = aws_ecr_repository.app.repository_url
}