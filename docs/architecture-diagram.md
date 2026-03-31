# Architecture Diagrams

## 1. Network Architecture

```mermaid
graph TB
    subgraph Internet
        USER[User / Browser]
        GH[GitHub Actions CI/CD]
    end

    subgraph AWS["AWS Account (us-east-1)"]
        subgraph VPC["VPC  10.0.0.0/16"]
            subgraph Public["Public Subnets (.0/24, .1/24, .2/24)"]
                ALB[Application Load Balancer]
                NAT[NAT Gateway ×3]
                MON[Monitoring EC2\nPrometheus + Grafana]
            end

            subgraph Private["Private Subnets (.10/24, .11/24, .12/24)"]
                ASG["Auto Scaling Group\n(EC2 + Docker app)"]
            end

            subgraph DB["DB Subnets (.20/24, .21/24, .22/24)"]
                RDS[(RDS MySQL\nMulti-AZ Primary)]
                RDSR[(RDS Read Replica\n— DR target)]
            end
        end

        subgraph Services["AWS Services"]
            ECR[ECR\nContainer Registry]
            SM[Secrets Manager\nDB Credentials]
            SSM[SSM Parameter\nStore]
            CW[CloudWatch\nLogs + Alarms]
            SNS[SNS\nAlert Emails]
            S3[S3\nState + Logs]
            GD[GuardDuty]
            SH[Security Hub]
            BKP[AWS Backup]
        end
    end

    subgraph DR["DR Region (us-west-2)"]
        S3DR[S3 Replica Bucket]
        BKVDR[Backup Vault DR]
    end

    USER -->|HTTPS| ALB
    GH -->|OIDC AssumeRole| ASG
    GH -->|Push image| ECR
    ALB --> ASG
    ASG -->|Port 3306| RDS
    ASG -->|Pull image| ECR
    ASG -->|Get secret| SM
    ASG -->|Get config| SSM
    ASG -->|Push logs| CW
    MON -->|Scrape /metrics :9100| ASG
    RDS -->|Async replication| RDSR
    CW -->|Trigger| SNS
    S3 -->|Cross-region replication| S3DR
    BKP -->|Copy| BKVDR
```

## 2. Three-Tier Application Architecture

```
┌─────────────────────────────────────────────────────────┐
│                   TIER 1 — PRESENTATION                 │
│                                                         │
│   ┌─────────────────────────────────────────────────┐   │
│   │         Application Load Balancer (ALB)         │   │
│   │  - HTTPS on port 443 (redirects HTTP → HTTPS)   │   │
│   │  - Health checks: GET /health → 200             │   │
│   │  - Access logs → S3                             │   │
│   └──────────────────────┬──────────────────────────┘   │
│                          │                              │
└──────────────────────────│──────────────────────────────┘
                           │
┌──────────────────────────│──────────────────────────────┐
│                   TIER 2 — APPLICATION                  │
│                          │                              │
│   ┌──────────────────────▼──────────────────────────┐   │
│   │           Auto Scaling Group (EC2)              │   │
│   │  - Amazon Linux 2023                            │   │
│   │  - Docker container (Flask app, port 5000)      │   │
│   │  - IMDSv2 only, encrypted EBS                   │   │
│   │  - SSM Session Manager (no bastion SSH needed)  │   │
│   │  - node_exporter on port 9100                   │   │
│   │  - CloudWatch agent → /aws/vpc/flowlogs         │   │
│   └──────────────────────┬──────────────────────────┘   │
│                          │                              │
└──────────────────────────│──────────────────────────────┘
                           │
┌──────────────────────────│──────────────────────────────┐
│                    TIER 3 — DATA                        │
│                          │                              │
│   ┌──────────────────────▼──────────────────────────┐   │
│   │           RDS MySQL 8 — Multi-AZ                │   │
│   │  - Primary in AZ-a, standby in AZ-b             │   │
│   │  - Encrypted at rest (KMS)                      │   │
│   │  - Automated backups + AWS Backup               │   │
│   │  - Read replica (DR failover target)            │   │
│   └─────────────────────────────────────────────────┘   │
│                                                         │
└─────────────────────────────────────────────────────────┘
```

## 3. CI/CD Pipeline Flow

```
Developer
   │
   │  git push / PR
   ▼
GitHub Actions — CI (ci.yml)
   ├── Lint: flake8, tflint, yamllint
   ├── Test: pytest
   ├── Docker build (no push)
   ├── Trivy image scan → FAIL on CRITICAL
   └── checkov IaC scan → FAIL on HIGH/CRITICAL
         │
         │  Merge to main
         ▼
GitHub Actions — Deploy Dev (deploy-dev.yml)
   ├── OIDC → assume dev IAM role (no static keys)
   ├── docker build + push → ECR (:git-sha + :latest)
   ├── terraform apply → dev environment
   └── ansible-playbook deploy-app.yml → rolling deploy (1 host at a time)
         │
         │  Manual trigger + human approval
         ▼
GitHub Actions — Deploy Prod (deploy-prod.yml)
   ├── terraform plan → artifact uploaded
   ├── ⏸ Human approval in GitHub Environment "production"
   ├── terraform apply (uses approved plan)
   └── ansible-playbook deploy-app.yml → rolling deploy
```

## 4. Monitoring & Alerting Flow

```
EC2 App Servers
   ├── node_exporter :9100 ──────────────┐
   └── Flask /metrics :5000 ─────────────┤
                                         ▼
                               Prometheus (port 9090)
                               EC2 Service Discovery
                                    via AWS tags
                                         │
                                         ▼
                                  Grafana (port 3000)
                               Pre-provisioned dashboards:
                               - Node metrics (CPU, MEM, DISK)
                               - App metrics (requests/s, latency, errors)

RDS + EC2 + ALB
   └── CloudWatch Metrics
         ├── Metric Filter: AppErrorCount
         ├── Metric Filter: ALB5xxCount
         ├── Alarm: CPU > 70% → ASG scale-out
         ├── Alarm: RDS storage < 5GB → SNS
         ├── Alarm: p95 latency > 2s → SNS
         └── SNS Topic → Email Notification
```

## 5. Disaster Recovery Architecture

```
PRIMARY (us-east-1)                     DR (us-west-2)
─────────────────────────               ─────────────────────
RDS Primary (Multi-AZ)   ──async──►    RDS Read Replica
   └── Failover: RDS promotes replica
       in ~2 min (Multi-AZ)
       or ~15 min (cross-region replica)

S3 Data Bucket            ──sync──►    S3 Replica Bucket
   └── Cross-region replication

AWS Backup Vault          ──copy──►    Backup Vault DR
   └── Daily snapshots copied

Recovery Steps (dr-failover.sh):
  1. Promote RDS read replica to primary
  2. Update SSM /prod/db/endpoint
  3. Trigger ASG instance refresh (picks up new DB endpoint)
  4. Verify ALB target group health
  5. Send SNS notification
  6. Update Route 53 (manual step)

RPO: ~5 minutes (transaction log backup frequency)
RTO: ~15 minutes (replica promotion + ASG refresh)
```
