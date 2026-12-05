# Arrise DevOps Assignment

This repo contains my solutions to the Arrise DevOps assignment. All infrastructure is written in Terraform across 5 tasks — EC2 provisioning, remote state setup, cross-account IAM, a CI-scoped IAM policy, and a bug fix.

---

## Repo Layout

```
Arrise-devops-assignment/
├── task1-ec2/
│   ├── main.tf           # EC2 resources, two for_each blocks (protected vs unprotected)
│   ├── variables.tf      # Single map variable driving all 5 instances
│   └── outputs.tf        # instance_ids and instance_private_ips
├── task2-remote-state/
│   ├── state_locking.tf  # Creates the S3 bucket and DynamoDB table
│   └── backend.tf        # Switches Terraform to use that S3 bucket as backend
├── task3-iam/
│   ├── account_a.tf      # Groups, users, roleA, roleB — Account A (000000000000)
│   └── account_b.tf      # S3 bucket and roleC — Account B (111111111111)
├── task4-ci-policy/
│   └── ci_policy.json    # Custom IAM policy for the ci user
├── task5-bugfix/
│   └── roleC_trust_fixed.tf  # Corrected version of the broken snippet
└── NOTES.md              # Answers to design questions and bug explanations
```

---

## Task 1 — EC2 Provisioning

Five instances, all coming from one `var.instances` map — no copy-pasted resource blocks. Each entry in the map sets the instance type, volume type, volume size, and key pair independently.

| Name | Instance Type | Volume | Size |
|---|---|---|---|
| app-server | t3.micro | gp3 | 20 GB |
| db-server | t3.small | io2 | 50 GB |
| cache-server | t3.medium | gp2 | 30 GB |
| worker-server | c5.large | io1 | 100 GB |
| bastion | t3.nano | standard | 8 GB |

All instances get `Name`, `Environment`, and `Owner` tags. `db-server` has `prevent_destroy = true` because it carries stateful data — losing it means a restore from backup, not just a re-launch. The other instances are stateless and don't need that protection. See NOTES.md for the full reasoning.

Outputs are two maps: instance name → instance ID, and instance name → private IP.

---

## Task 2 — Remote State

By default Terraform writes state to a local file, which breaks completely when two people run apply at the same time — they each read stale state, make conflicting changes, and write different state files back. There's no error, just silent corruption.

The fix is in two steps:

1. Run `state_locking.tf` first (with a local backend) to create the S3 bucket and DynamoDB table.
2. Add `backend.tf` and run `terraform init -migrate-state` to move state into S3.

After that, every apply reads from and writes to the same S3 object. DynamoDB handles locking — the first apply writes a lock record, and any other apply that starts while that lock exists fails immediately with a message showing who holds it. NOTES.md goes into more detail on exactly what breaks without this.

---

## Task 3 — Cross-Account IAM

**Account A (000000000000)**

| Name | Type | Purpose |
|---|---|---|
| group1 | IAM Group | `engine` and `ci` — programmatic access only, console login denied |
| group2 | IAM Group | `alice` and `bob` — full admin access including console |
| roleA | IAM Role | All AWS services, IAM explicitly denied |
| roleB | IAM Role | One permission only: assume roleC in Account B |

**Account B (111111111111)**

| Name | Type | Purpose |
|---|---|---|
| arrise-cross-account-data | S3 Bucket | The named bucket roleC can access |
| roleC | IAM Role | Full access to that bucket, trust policy locked to roleB's ARN only |

The trust policy on roleC uses roleB's specific ARN, not the Account A root. NOTES.md explains why that distinction matters and why I wouldn't use IAM users with static keys for `engine` and `ci` in a real setup.

---

## Task 4 — CI Policy

`ci_policy.json` covers exactly three things:

- Push a Docker image to the `arrise-app` ECR repository
- Update the task definition and service for `arrise-service` in `arrise-cluster`
- Read (not write) objects from the `arrise-ci-artifacts` S3 bucket

`iam:PassRole` is included because ECS needs it when registering a task definition, but it's locked down with a `PassedToService` condition so it only works for `ecs-tasks.amazonaws.com`.

Nothing else is in there — no delete actions, no S3 writes, no IAM, no EC2. NOTES.md lists everything that was considered and left out intentionally.

---

## Task 5 — Bug Fix

The original snippet had two problems:

**Wrong principal type in the trust policy**

```hcl
# broken
identifiers = ["arn:aws:iam::000000000000:user/roleB"]

# fixed
identifiers = ["arn:aws:iam::000000000000:role/roleB"]
```

`roleB` is a role, not a user. The `user/` path doesn't match anything, so every `AssumeRole` call gets denied. Changing it to `role/` points to the right resource.

**S3 resource wildcard in the permissions policy**

```json
// broken
"Resource": "*"

// fixed
"Resource": [
  "arn:aws:s3:::arrise-cross-account-data",
  "arn:aws:s3:::arrise-cross-account-data/*"
]
```

`"*"` gave roleC access to every S3 bucket, not just the one it's supposed to touch. The fix scopes it to the bucket itself (needed for `ListBucket`) and the objects inside it (needed for `GetObject`, `PutObject`, etc.).

The full explanation is in NOTES.md.

---

## Requirements

- Terraform >= 1.6.0
- AWS CLI with profiles or assumed roles configured for both accounts

## Running it

```bash
# Task 1
cd task1-ec2
terraform init && terraform apply

# Task 2 — create state infrastructure first, then migrate
cd task2-remote-state
terraform init
terraform apply -target=aws_s3_bucket.tf_state -target=aws_dynamodb_table.tf_locks
terraform init -migrate-state

# Task 3
cd task3-iam
terraform init && terraform apply
```
