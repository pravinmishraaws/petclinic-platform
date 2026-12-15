# ADR-0001: All-Public Subnet Design (No NAT Gateway)

**Status:** Accepted
**Date:** 2026-12-12
**Last Updated:** 2026-12-12

**Purpose:** Records why every petclinic VPC uses only public subnets, with no NAT Gateway or VPC endpoints, and which controls make up for the reduced network isolation.

**Related:** PETPLAT-6, PETPLAT-8, PETPLAT-81 · `terraform/modules/vpc/` · [Technical Spec: VPC Network Design](../technical-spec.md)

---

## Context

The platform runs Spring Petclinic Microservices on EKS with an RDS MySQL backend, in two environments (dev and prod) in us-east-1. It is a learning project: each student pays for their own AWS account.

The usual production layout puts EKS nodes and RDS in **private subnets**. Their outbound traffic (ECR image pulls, EKS API, STS, Secrets Manager) then has to leave through one of two paths:

| Option | Approx. monthly cost per environment |
|--------|-------------------------------------|
| NAT Gateway (one per AZ for HA, 2 AZs) | ~$35–65 + $0.045/GB processed |
| VPC interface endpoints (ECR API, ECR DKR, STS, Secrets Manager, + S3 gateway), per AZ | ~$22–65 |
| Internet Gateway only (all-public) | $0 |

The whole environment is budgeted at about **$80/month**, and $73 of that is the EKS control plane, which can't be avoided. Either private-subnet option would nearly double the cost. VPC endpoints were planned as a separate story (PETPLAT-7), which was dropped for this reason.

## Decision

Use an **all-public subnet design** in both dev and prod:

- One VPC per environment (dev `10.0.0.0/16`, prod `10.1.0.0/16`).
- Two public subnets (`/24`) spread across `us-east-1a` and `us-east-1b`.
- One Internet Gateway and one public route table (`0.0.0.0/0 → IGW`).
- **No** NAT Gateway, **no** private subnets, **no** VPC endpoints.
- EKS nodes, the EKS control-plane network interfaces, RDS and the ALB all live in the public subnets.
- **Security groups are the perimeter.** They are the main access-control boundary, and their rules must be as tight as they would be in a private-subnet design.

## Compensating Controls

Implemented in `terraform/modules/vpc/security_groups.tf`:

| Control | Implementation |
|---------|----------------|
| Only the ALB is open to the internet | ALB SG: ingress TCP 80/443 from `0.0.0.0/0`. No other SG has `0.0.0.0/0` ingress (CLAUDE.md security rule 3). |
| Security groups reference each other instead of CIDR ranges | Nodes accept traffic only from the ALB SG (30000–32767, 8080), the cluster SG and themselves. The cluster SG accepts 443 only from the node SG. |
| Database isolation | RDS SG: ingress TCP 3306 **only** from the node SG, and no egress rules. |
| Default SG locked down | `aws_default_security_group` managed with no rules, so nothing can use it by accident. |
| No direct admin access | No SSH (22) or other management ports open. Admin access is through `kubectl` via the EKS API. |
| Separate rule resources | Standalone `aws_vpc_security_group_ingress_rule` / `egress_rule` resources, each with a description, so they're easy to review and audit. |
| Automated checks | Checkov scans and the security-auditor agent review every SG change before apply. `terraform plan -out` is required before apply. |
| RDS not publicly accessible *(planned, E-5)* | Set `publicly_accessible = false` on the RDS instance so it gets no public DNS/IP, even in a public subnet. Not yet in the tech spec; add it when building the RDS module. |

## Consequences

**Positive**

- Saves about $35–65/month per environment compared with NAT (and about $22–65 compared with VPC endpoints).
- Simpler network: one route table, no per-AZ NAT to manage, and fewer things to troubleshoot.
- Nodes reach ECR, the EKS API, STS and Secrets Manager directly through the IGW.
- Students learn security-group design in depth, because the rules are the only thing keeping resources private.

**Negative**

- **Less defense-in-depth.** A single bad security group rule (for example, 3306 open to `0.0.0.0/0`) exposes the resource immediately, because there's no private subnet behind it.
- Nodes have public IPs, so internet scanners can see them, even though the security groups drop the traffic.
- No central outbound chokepoint. Traffic leaves from many node IPs rather than one fixed NAT IP, which makes it harder to allowlist or monitor egress.
- Not a production-grade pattern. Some compliance frameworks expect databases and workloads to be in private subnets.

**Reversing this decision**

In a real production setup, change `terraform/modules/vpc/` to:

1. Add private subnets (one per AZ) for the EKS nodes and RDS.
2. Add one NAT Gateway per AZ, or VPC endpoints, with private route tables.
3. Keep the public subnets for the ALB only, tagged `kubernetes.io/role/elb=1`, and tag the private subnets `kubernetes.io/role/internal-elb=1`.
4. Keep the existing security group rules, which work the same in either design.
