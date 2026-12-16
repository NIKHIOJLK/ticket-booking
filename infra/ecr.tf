# Container registries. Tags are immutable (each image is the git commit it was
# built from), images are scanned on push, and only the last 10 are kept.

locals {
  repositories = {
    api      = "${var.project}/api"
    conveyor = "${var.project}/conveyor"
  }
}

resource "aws_ecr_repository" "repo" {
  for_each             = local.repositories
  name                 = each.value
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true

  image_scanning_configuration {
    scan_on_push = true
  }
}

resource "aws_ecr_lifecycle_policy" "keep_recent" {
  for_each   = aws_ecr_repository.repo
  repository = each.value.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep the 10 most recent images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 10
      }
      action = { type = "expire" }
    }]
  })
}
