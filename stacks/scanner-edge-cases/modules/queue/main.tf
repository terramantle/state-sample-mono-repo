# A trivial module whose only job is to put a resource BEHIND a module
# boundary in state, so the scanner's module-path handling has something to
# chew on. Deliberately declares the same type/name pair the root uses.

terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "registry.opentofu.org/hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

variable "queue_name" {
  description = "Queue name."
  type        = string
}

resource "aws_sqs_queue" "collision" {
  name = var.queue_name
}

output "queue_url" {
  description = "Queue URL."
  value       = aws_sqs_queue.collision.url
}

output "queue_arn" {
  description = "Queue ARN."
  value       = aws_sqs_queue.collision.arn
}
