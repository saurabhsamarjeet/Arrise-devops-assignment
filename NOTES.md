# NOTES.md — Arrise DevOps Assignment

---

## Task 1 — Which instance has `prevent_destroy` and why

The **`db-server`** instance is the one protected with `lifecycle { prevent_destroy = true }`.

**Reasoning:**  
`db-server` uses an `io2` volume, which signals that it carries a performance-sensitive, stateful workload (a database). Databases are the hardest class of resource to recover from an accidental deletion: unlike a stateless app server you can re-launch in seconds, a database requires restoring from a backup, replaying WAL logs, and re-pointing every dependent service. The recovery window for even a well-maintained database is measured in tens of minutes to hours, with real risk of data loss in the gap between the last snapshot and the deletion.

`prevent_destroy` acts as a last-resort guardrail. It will not stop someone from manually deleting the instance through the AWS Console, but it will stop `terraform destroy` or a careless `terraform apply` (after removing the resource block) from wiping it without an explicit override.

The other instances (app-server, cache-server, worker-server, bastion) are stateless or easily re-created, so the overhead of removing the lifecycle block before legitimate decommissioning is not worth it for them.

---

## Task 2 — Local state vs. remote state with locking

### What happens today (local state, no locking)

When Terraform runs with local state, the `terraform.tfstate` file lives on the engineer's workstation. If two people run `terraform apply` simultaneously:

1. Both start by reading their local copy of state, which may already be out of date.
2. Both compute a plan against whatever AWS currently has, potentially overlapping or contradicting each other.
3. Both write their own updated state back to their own local file.

The result is a **split-brain**: each engineer ends up with a different state file that partially reflects reality. Neither file is authoritative. The next `plan` or `apply` by either person will propose changes based on stale state, which can destroy resources the other person just created, or silently ignore drift. There is no error — Terraform simply cannot know another run is happening.

### How the S3 + DynamoDB backend fixes this

**Single source of truth (S3):** State is stored in a versioned S3 bucket. Every engineer reads from and writes to the same file. Versioning means the previous state is preserved before each write, so you can roll back a botched apply.

**Exclusive locking (DynamoDB):** When `terraform apply` starts, it writes a lock record to the DynamoDB table (using a conditional `PutItem` that only succeeds if no lock already exists). Any second `apply` that starts while the lock is held immediately fails with a clear message naming who holds the lock and when they acquired it. The lock is released atomically when the first apply finishes. This reduces the concurrent-apply problem to a serialization point with a human-readable error, instead of silent data corruption.

---

## Task 3 — IAM design questions

### 1. Would you give `engine` and `ci` IAM users with access keys in a real production setup?

No. Long-lived IAM user access keys are a significant credential management burden and a common source of leaks. In a real production setup:

- **`ci`** would not be an IAM user at all. Modern CI platforms (GitHub Actions, GitLab CI, Buildkite) support OIDC federation: the pipeline authenticates with its identity provider's OIDC token and exchanges it for short-lived AWS credentials by assuming an IAM role. No static key is ever created, stored, or rotated. If the CI platform does not support OIDC, the next best option is to store the key in a secrets manager (AWS Secrets Manager or HashiCorp Vault) with automatic rotation, and inject it into the job at runtime — never in environment variables baked into an image.

- **`engine`** (a service or automation account) should similarly use an IAM role tied to the compute it runs on (EC2 instance profile, ECS task role, Lambda execution role). If it runs outside AWS, the same OIDC or secrets-manager pattern applies.

The key concern is not whether access keys *can* work — they can — but that static keys have an indefinite lifetime until explicitly rotated or revoked, and they tend to leak into code, config files, CI logs, and Docker images. Short-lived credentials issued via `sts:AssumeRole` expire automatically and reduce the blast radius of any single leaked token.

### 2. Why does it matter whether roleC's trust policy trusts the whole Account A root vs. roleB's specific ARN?

Trusting `arn:aws:iam::000000000000:root` (the account root) does **not** mean only the root user can assume the role. It means any principal in Account A that has been explicitly granted `sts:AssumeRole` on roleC's ARN — by any policy in Account A — can assume it. The account root trust is a delegation of *authorization* to Account A's own IAM system, not a grant to a single identity.

Trusting `arn:aws:iam::000000000000:role/roleB` specifically means the trust policy itself is the access control. Only roleB can present credentials for the AssumeRole call that will be accepted. Even if someone in Account A creates a new admin user and explicitly grants them `sts:AssumeRole` on roleC, the call will be denied because roleC's trust policy lists exactly one principal.

The practical consequence: if you trust the account root, any future IAM policy change in Account A — including an accidental one — could inadvertently grant an unexpected principal access to roleC and therefore to the S3 bucket in Account B. Pinning to the specific role ARN makes the cross-account boundary explicit and hard to widen by accident.

---

## Task 4 — What was deliberately left out of the CI policy

The `ci_policy.json` grants only the permissions a CI pipeline actually exercises. The following were considered and explicitly excluded:

| Omitted permission | Reason |
|--------------------|--------|
| `ecr:DeleteRepository`, `ecr:BatchDeleteImage` | CI pushes images; it has no business deleting the repository or purging existing tags. |
| `ecs:DeleteService`, `ecs:DeregisterTaskDefinition`, `ecs:StopTask` | CI deploys new tasks; stopping or deleting running tasks is an operator action, not a pipeline action. |
| `ecs:CreateService`, `ecs:CreateCluster` | Infrastructure provisioning is Terraform's job, not the CI pipeline's. |
| `s3:PutObject`, `s3:DeleteObject` on the artifact bucket | The requirement is read-only access to build artifacts. Write access would let a compromised pipeline tamper with artifacts consumed by other jobs. |
| `iam:*` | No IAM changes are needed to push an image or update a service. |
| `ec2:*`, `cloudwatch:*`, `logs:*` | None of these are required for the stated operations. Broad service access from a CI identity is a common path for privilege escalation. |
| `ecr:GetAuthorizationToken` on a specific resource | The Docker credential helper calls this action against `*` (it does not accept a resource ARN); scoping it is not possible, so no additional actions were added under it. |

The `iam:PassRole` permission is included with a strict `iam:PassedToService` condition because ECS requires the caller to pass the task execution role and task role when registering a new task definition. Without the condition, `PassRole` would be over-broad; with it, the roles can only be passed to `ecs-tasks.amazonaws.com`.

---

## Task 5 — Bug explanation

The original snippet had two independent bugs.

### Bug 1 — Wrong principal type in the trust policy

**Original:**
```json
"identifiers": ["arn:aws:iam::000000000000:user/roleB"]
```

**Fixed:**
```json
"identifiers": ["arn:aws:iam::000000000000:role/roleB"]
```

`roleB` is an IAM **role**, not an IAM **user**. The ARN path segment `user/` resolves to the IAM user namespace. No IAM user named `roleB` exists (and even if it did, it would be the wrong identity). Because the principal ARN in the trust policy did not match the ARN of the actual caller, AWS evaluated the trust policy, found no matching principal, and returned an `AccessDenied` / "not authorized to assume role" error on every `AssumeRole` call, regardless of what permissions roleB itself had. Changing `user/` to `role/` makes the ARN resolve to the correct IAM role.

### Bug 2 — Overly broad resource in the permissions policy

**Original:**
```json
"Action": "s3:*",
"Resource": "*"
```

**Fixed:**
```json
"Action": "s3:*",
"Resource": [
  "arn:aws:s3:::arrise-cross-account-data",
  "arn:aws:s3:::arrise-cross-account-data/*"
]
```

`Resource = "*"` grants roleC full S3 access to every bucket in the account (and potentially cross-account buckets that allow it). The stated requirement is full access to **one specific named bucket**. Beyond the security problem (over-permissioning), this also fails the stated design goal from Task 3 that roleC should be scoped to a single bucket. The fix lists both the bucket ARN (required for bucket-level actions like `s3:ListBucket`) and the object prefix ARN (required for object-level actions like `s3:GetObject`, `s3:PutObject`).
