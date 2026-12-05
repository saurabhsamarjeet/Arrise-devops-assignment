# Merge the two for_each maps so callers get a single map regardless of
# which instance is marked protected.

output "instance_ids" {
  description = "Map of instance name → instance ID."
  value = merge(
    { for k, v in aws_instance.unprotected : k => v.id },
    { for k, v in aws_instance.protected : k => v.id }
  )
}

output "instance_private_ips" {
  description = "Map of instance name → private IP address."
  value = merge(
    { for k, v in aws_instance.unprotected : k => v.private_ip },
    { for k, v in aws_instance.protected : k => v.private_ip }
  )
}
