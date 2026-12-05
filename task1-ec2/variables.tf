variable "instances" {
  description = "Map of EC2 instance configurations. Each key becomes the Name tag and map key in outputs."
  type = map(object({
    instance_type = string
    volume_type   = string
    volume_size   = number
    key_name      = string
  }))

  default = {
    "app-server" = {
      instance_type = "t3.micro"
      volume_type   = "gp3"
      volume_size   = 20
      key_name      = "arrise-key-app"
    }
    "db-server" = {
      instance_type = "t3.small"
      volume_type   = "io2"
      volume_size   = 50
      key_name      = "arrise-key-db"
    }
    "cache-server" = {
      instance_type = "t3.medium"
      volume_type   = "gp2"
      volume_size   = 30
      key_name      = "arrise-key-cache"
    }
    "worker-server" = {
      instance_type = "c5.large"
      volume_type   = "io1"
      volume_size   = 100
      key_name      = "arrise-key-worker"
    }
    "bastion" = {
      instance_type = "t3.nano"
      volume_type   = "standard"
      volume_size   = 8
      key_name      = "arrise-key-bastion"
    }
  }
}

variable "ami_id" {
  description = "AMI ID to use for all instances (Amazon Linux 2023 in eu-west-1 as a default)."
  type        = string
  default     = "ami-0a9d27a9f4f5c0efc"
}

variable "subnet_id" {
  description = "Subnet ID in which to launch the instances."
  type        = string
  default     = "subnet-0123456789abcdef0"
}

variable "environment" {
  description = "Environment tag value applied to every instance."
  type        = string
  default     = "dev"
}

variable "owner" {
  description = "Owner tag value applied to every instance."
  type        = string
  default     = "arrise-devops"
}

variable "prevent_destroy_instance" {
  description = "The Name key of the instance that should have prevent_destroy = true in its lifecycle block."
  type        = string
  default     = "db-server"
}
