# Architecture Decisions

This document records the key architectural decisions made when designing Linkly's Internal Developer Platform (IDP), including the reasoning, alternatives considered and trade-offs.

## 1. Shared EKS Cluster for Development and Production

**Decision:** Use one EKS cluster with separate `dev` and `prod` namespaces.

**Reasoning:**
- Reduces infrastructure costs compared with running separate clusters.
- Allows both environments to use the same platform tooling.
- Makes it easier to standardise deployments across squads.

**Alternatives considered:**
- Separate EKS clusters for development and production.
- Separate clusters for each engineering squad.

**Trade-offs:**
- Lower cost and less operational overhead.
- Namespaces provide logical separation, not complete isolation.
- A cluster-level failure can affect both environments.
- RBAC, network policies and resource quotas are needed to strengthen separation.

## 2. GitHub as the Developer Front Door

**Decision:** Use GitHub repository templates and GitHub Actions to provide self-service service creation instead of deploying Backstage.

**Reasoning:**
- Developers can create new services from standardised templates.
- Templates provide the initial repository structure, Dockerfile, CI workflow, Helm values and documentation.
- GitHub Actions automates repository setup.
- Avoids the hosting, database and maintenance costs of a dedicated developer portal.

**Alternatives considered:**
- Backstage developer portal.
- Manually creating repositories and configuring services.

**Trade-offs:**
- Lower cost and simpler to operate.
- Less polished than a dedicated developer portal.
- Does not provide Backstage's full service catalogue and plugin ecosystem.
- Templates must remain flexible enough to support different service types and languages.

## 3. Separate Platform, Development and Production Terraform State

**Decision:** Use separate Terraform state files for shared platform infrastructure, development and production.

**Reasoning:**
- Shared infrastructure should not be owned by either application environment.
- Prevents destroying development infrastructure from accidentally affecting shared platform components.
- Allows environments to be managed independently.
- Makes infrastructure ownership clearer.

**Alternatives considered:**
- One state file for the entire infrastructure.
- Development owning both shared and development infrastructure.

**Trade-offs:**
- Better separation and reduced risk of accidental changes.
- More Terraform configurations and state files to maintain.
- Dependencies between states must be managed carefully.

## 4. Managed Node Groups

**Decision:** Use EKS managed node groups for Kubernetes worker nodes.

**Reasoning:**
- AWS manages the underlying EC2 instance lifecycle and node group integration.
- Reduces the operational burden of managing worker nodes manually.
- Supports distributing worker nodes across the three Availability Zones.

**Alternatives considered:**
- Self-managed EC2 worker nodes.
- EKS Fargate profiles.

**Trade-offs:**
- Simpler node management and integration with EKS.
- Less control over the underlying node lifecycle than self-managed nodes.
- Worker nodes still require capacity planning, upgrades and monitoring.

## 5. AWS Network Load Balancer in Front of Traefik

**Decision:** Use an AWS Network Load Balancer as the external entry point, forwarding traffic to Traefik inside EKS.

**Reasoning:**
- Provides a single public entry point for application traffic.
- Traefik handles routing to individual Kubernetes services.
- Avoids provisioning a separate public load balancer for every application.
- Keeps external traffic handling separate from Kubernetes ingress routing.

**Alternatives considered:**
- AWS Application Load Balancer with AWS Load Balancer Controller.
- Separate load balancers for individual services.

**Trade-offs:**
- Clear separation between AWS-level traffic distribution and Kubernetes routing.
- Requires maintaining Traefik as an additional cluster component.
- Introduces another layer to troubleshoot.

## 6. Prometheus for Metrics Collection

**Decision:** Use Prometheus alongside Grafana for application and infrastructure metrics.

**Reasoning:**
- Provides a consistent metrics collection approach across services.
- Integrates naturally with Kubernetes.
- Supports service-level dashboards and alerting.
- Gives on-call engineers visibility into application health and performance.

**Alternatives considered:**
- AWS CloudWatch as the primary metrics platform.
- Separate monitoring solutions for each squad.

**Trade-offs:**
- Flexible and integrates well with Kubernetes.
- Requires maintaining Prometheus, storage and retention settings.
- Metrics storage and resource consumption can increase costs.

## 7. AWS Secrets Manager for Application Secrets

**Decision:** Use AWS Secrets Manager to store application secrets and make them available to workloads through External Secrets Operator.

**Reasoning:**
- Keeps sensitive values out of Git repositories and container images.
- Provides centralised secret storage.
- Supports per-service access through individual IAM permissions.
- Allows Kubernetes secrets to be synchronised from AWS.

**Alternatives considered:**
- Storing secrets directly in Kubernetes Secrets.
- Using encrypted secrets committed to Git.

**Trade-offs:**
- Centralised management and access control.
- Additional AWS service costs and configuration.
- Secret rotation and synchronisation need to be managed.

## 8. Amazon SQS for Asynchronous Processing

**Decision:** Use Amazon Simple Queue Service (SQS) to decouple background processing from application services.

**Reasoning:**
- The `click-worker` service needs to consume queued click events.
- SQS allows services to send messages without waiting for background processing to finish.
- Decouples message producers from consumers.
- Automatically manages the underlying queue infrastructure.
- Supports independent scaling of background workers.

**Alternatives considered:**
- Redis as a message broker.
- RabbitMQ running inside EKS.
- Synchronous processing directly within the application.

**Trade-offs:**
- Managed service reduces infrastructure maintenance.
- Messages can be processed asynchronously, improving resilience during traffic spikes.
- SQS introduces additional AWS costs, although it is usage-based.
- Consumers must handle retries, duplicate message delivery and failed messages.
- A dead-letter queue (DLQ) should capture messages that repeatedly fail processing.

---
---
## 1. Developer Self-Service

GitHub Actions will act as the developer front door using the `workflow_dispatch` trigger.

Developers provide:

- Service name and owning team.
- Programming language (Python or Go).
- Service type (web service or queue worker).
- Service description.

The workflow validates the request and generates a repository containing starter application code, a Dockerfile and references to versioned reusable CI/CD workflows.

The application is then handed over to the build and deployment pipelines.

Web services receive an HTTPS endpoint, while queue workers operate without requiring a public endpoint. Both receive monitoring dashboards and alerts.

Progress, failures, repository links and deployment status are reported through GitHub Actions.

### Alternatives and Trade-offs

| Option | Advantages | Disadvantages |
|---|---|---|
| GitHub Actions (chosen) | Existing tooling, quick implementation, low maintenance | Limited interface and customisation |
| Backstage | Rich developer experience, central service catalogue | Additional hosting, development and maintenance |
| Custom CLI | Flexible and terminal-friendly | Requires installation, distribution and version management |

**Justification:** GitHub Actions provides sufficient functionality without introducing unnecessary complexity. A dedicated portal could be introduced later if developer adoption and requirements justify it.

## 2. Reliability and Failure Recovery

The automation must safely handle repeated requests, interruptions and temporary failures.

| Mechanism | Purpose |
|---|---|
| Idempotency | Prevent duplicate repositories and resources. |
| S3 checkpointing | Persist request progress between workflow runs. |
| Reconciliation | Verify actual resources against recorded progress. |
| Bounded retries | Retry temporary failures using exponential backoff. |
| Failure recovery | Resume from the last verified successful stage. |
| Concurrency control | Prevent simultaneous requests from creating duplicates. |

Invalid requests and permanent failures stop the workflow and report actionable errors.

### Alternatives and Trade-offs

| Option | Advantages | Disadvantages |
|---|---|---|
| S3 checkpointing (chosen) | Durable, relatively simple and low-cost storage | Requires careful concurrency and conditional update handling |
| DynamoDB | Conditional updates and structured request tracking | Additional service and configuration complexity |
| Local runner storage | Simple to implement | Progress can be lost when the runner terminates |

**Justification:** S3 provides persistent progress storage without introducing a dedicated database. However, checkpoint locking and reconciliation must be implemented correctly.

Bounded retries improve resilience but increase execution time. Permanent failures should not be retried unnecessarily.

## 3. AWS Resource Requests

Developers request S3 buckets and SQS queues through reviewed pull requests.

### Provisioning workflow

1. Developer submits a resource request through a PR.
2. Automated checks validate ownership, configuration and resource limits.
3. Terraform generates a plan.
4. The plan is published on the PR.
5. An independent reviewer approves the changes.
6. Branch protection enforces approval requirements.
7. Merging triggers Terraform apply.
8. The provisioning result is reported to the developer.

Terraform uses approved modules, remote state and state locking to manage resources consistently.

### Alternatives and Trade-offs

| Option | Advantages | Disadvantages |
|---|---|---|
| Reviewed PRs (required) | Auditable, version-controlled and independently approved | Approval introduces waiting time |
| Direct automated provisioning | Faster resource creation | Greater risk of unreviewed changes |
| Manual AWS console provisioning | Straightforward for individual requests | Configuration drift, inconsistent resources and manual effort |

**Justification:** Reviewed PRs satisfy the project requirements and Amara's security concerns. The additional approval time is an acceptable trade-off for accountability and reduced security risk.

The team must establish how to ensure the applied Terraform changes match the reviewed changes.

## 4. Access and Security

### Pipeline authentication

GitHub Actions authenticates to AWS using OIDC and temporary credentials rather than long-lived AWS access keys.

### Provisioning permissions

The provisioning IAM role operates under least privilege and an approved permissions boundary.

The pipeline must:

- Provision only approved resources and configurations.
- Require approved boundaries on newly created application roles.
- Be prevented from removing, replacing or weakening those boundaries.
- Have restricted IAM role creation, assumption and passing permissions.
- Be prevented from granting unauthorised access to other teams' resources.

### Application permissions

Each service receives a dedicated Kubernetes Service Account associated with a restricted IAM role through EKS Pod Identity.

**Access flow:**

Service Pod → Service Account → EKS Pod Identity → Service IAM role → Own S3 bucket / SQS queue

Applications receive automatically refreshed temporary credentials and can access only their authorised resources.

Provisioning permissions remain separate from application runtime permissions.

### Alternatives and Trade-offs

| Option | Advantages | Disadvantages |
|---|---|---|
| OIDC (required) | Temporary credentials, no manually stored AWS keys | Requires correctly configured IAM trust policies |
| Long-lived AWS keys | Simple initial configuration | Credential exposure and rotation risks |
| Per-service IAM roles (chosen) | Least privilege, isolation and reduced blast radius | More IAM roles and associations to manage |
| Shared IAM role | Fewer identities to maintain | Increased cross-service security risk |
| EKS Pod Identity (required) | Temporary credentials and straightforward EKS integration | Requires the Pod Identity Agent and correct workload associations |
| IRSA | Established OIDC-based Kubernetes authentication | Additional OIDC provider and trust configuration |

**Justification:** Separate identities and temporary credentials reduce the impact of compromised applications. Permissions boundaries provide additional protection against privilege escalation.

The additional IAM management complexity is acceptable because role creation and configuration will be automated.

## 5. Security and Cost Safeguards

- Validate requests and verify team ownership.
- Restrict requests to approved S3 and SQS configurations.
- Block public S3 access.
- Enforce resource quotas and configuration limits.
- Restrict cross-team access through IAM and Kubernetes RBAC.
- Tag resources with team, service, environment and cost centre where supported.
- Monitor spending through AWS budget alerts.
- Integrate with the platform teardown process.

### Trade-offs

Strict validation and resource limits reduce security risks and unnecessary spending but may restrict developers with unusual requirements.

An approved exception process could provide flexibility without weakening the standard Golden Path.

Budget alerts provide spending visibility but do not automatically prevent overspending. Preventive restrictions and teardown are therefore also required.

## 6. Stakeholder Requirements

| Stakeholder | How the architecture addresses their needs |
|---|---|
| Priya — Developer | Simple self-service without manual tickets or Kubernetes configuration. |
| Tom — Senior Developer | Python, Go, web services, workers and configurable templates. |
| Amara — Security | Reviewed AWS changes, least privilege and temporary credentials. |
| Dan — Finance | Resource restrictions, tagging, budget monitoring and teardown. |
| Jas — On-call Engineer | Standardised services, ownership information and monitoring. |
| Kemi — CTO | Fast, secure service creation without unnecessary portal complexity. |

## 7. Team Integration

| Area | Dependencies to agree |
|---|---|
| Infrastructure | Terraform modules, remote state, checkpoint storage, IAM boundaries, OIDC, Pod Identity Agent and teardown. |
| CI/CD | Repository templates, reusable workflow inputs, version tags, image builds, security scanning and GitOps handoff. |
| Deployment | Shared Helm chart, Argo CD ApplicationSets, Service Accounts, namespaces, HTTPS, monitoring and readiness reporting. |

Terraform manages AWS resources, IAM roles and Pod Identity associations.

Helm and Argo CD manage application deployment and Kubernetes Service Accounts.

This separation avoids overlapping resource ownership and unnecessary infrastructure provisioning when applications scale.

## 8. Outstanding Decisions

The following must be agreed before implementation:

- Secure GitHub repository creation permissions.
- Request schema and team ownership validation.
- Checkpoint locking and concurrent request handling.
- Terraform plan and apply consistency.
- Resource quotas and spending limits.
- Exact IAM permissions and boundary enforcement.
- Kubernetes RBAC and namespace isolation.
- Checkpoint reconciliation following teardown.
- Worker readiness and resource approval impact on the 30-minute target.
- Integration contracts between platform components.

## 9. Expected Outcome

A secure, reliable and repeatable developer self-service platform that:

- Reduces service creation time from two weeks to a target of 30 minutes.
- Standardises application creation across teams.
- Recovers from failures without duplicating resources.
- Ensures AWS changes are reviewed and auditable.
- Prevents unnecessary AWS access and limits spending risks.

**Status:** Architecture proposal — pending team agreement, implementation and testing.

## References

- [Golden Path Requirements](https://github.com/codercohq/golden-path)
- [Linkly Company Background](https://github.com/codercohq/golden-path/blob/main/linkly/company.md)
- [Stakeholder Interviews](https://github.com/codercohq/golden-path/blob/main/linkly/interviews.md)




