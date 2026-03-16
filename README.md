# AWS Multi-Region Pilot Light DR Deployment

## Architecture Overview

This project implements a **Pilot Light Disaster Recovery** architecture on AWS with:

```
                        ┌──────────────┐
                        │   Route 53   │
                        │  (Failover)  │
                        └──────┬───────┘
                               │
              ┌────────────────┴────────────────┐
              │                                 │
     ┌────────▼─────────┐            ┌──────────▼────────┐
     │  PRIMARY REGION   │            │    DR REGION       │
     │   (us-east-1)     │            │   (us-west-2)      │
     │                   │            │                    │
     │  ┌─────────────┐  │            │  ┌──────────────┐  │
     │  │     ALB      │  │            │  │     ALB      │  │
     │  └──────┬──────┘  │            │  └──────┬───────┘  │
     │         │         │            │         │(inactive)│
     │  ┌──────▼──────┐  │            │  ┌──────▼───────┐  │
     │  │ Frontend ASG │  │            │  │ Frontend ASG │  │
     │  │  (2 inst.)   │  │            │  │ (0 inst.)    │  │
     │  └──────┬──────┘  │            │  └──────┬───────┘  │
     │         │         │            │         │          │
     │  ┌──────▼──────┐  │            │  ┌──────▼───────┐  │
     │  │  App Srv ASG │  │            │  │  App Srv ASG │  │
     │  │  (2 inst.)   │  │            │  │  (0 inst.)   │  │
     │  └──────┬──────┘  │            │  └──────┬───────┘  │
     │         │         │            │         │          │
     │  ┌──────▼──────┐  │            │  ┌──────▼───────┐  │
     │  │Aurora Primary│◄─┼── Async ──┼─►│Aurora Replica │  │
     │  │  + Replica   │  │  Repl.    │  │  + Snapshot   │  │
     │  └─────────────┘  │            │  └──────────────┘  │
     └───────────────────┘            └────────────────────┘
```

## Components

| Component | Primary Region | DR Region |
|-----------|---------------|-----------|
| VPC | 2 AZs, public + private subnets | 2 AZs, public + private subnets |
| ALB | Active, serving traffic | Pre-configured, inactive |
| Frontend ASG | 2 instances (min=2, max=4) | 0 instances (min=0, max=4) |
| App Server ASG | 2 instances (min=2, max=4) | 0 instances (min=0, max=4) |
| Aurora MySQL | Primary writer + read replica | Cross-region read replica |
| Route 53 | Failover routing - PRIMARY | Failover routing - SECONDARY |

## Project Structure

```
├── frontend/               # Frontend web application (HTML/CSS/JS)
│   ├── index.html
│   ├── css/style.css
│   ├── js/app.js
│   └── images/
├── backend/                # Node.js backend application
│   ├── server.js
│   ├── package.json
│   ├── config/
│   └── routes/
├── terraform/              # Infrastructure as Code
│   ├── main.tf             # Root module
│   ├── variables.tf
│   ├── outputs.tf
│   ├── providers.tf
│   ├── modules/
│   │   ├── vpc/
│   │   ├── alb/
│   │   ├── asg/
│   │   ├── aurora/
│   │   └── route53/
│   └── environments/
│       ├── primary/
│       └── dr/
├── scripts/                # Deployment & DR scripts
│   ├── deploy.sh
│   ├── failover.sh
│   └── userdata-frontend.sh
│   └── userdata-backend.sh
├── .github/workflows/      # CI/CD pipeline
│   └── deploy.yml
└── docs/                   # Documentation
    └── STEP_BY_STEP_GUIDE.md
```

## Quick Start

```bash
# 1. Clone the repository
git clone https://github.com/YOUR_USERNAME/aws-pilot-light-dr.git
cd aws-pilot-light-dr

# 2. Configure AWS credentials
aws configure --profile primary
aws configure --profile dr

# 3. Deploy with Terraform
cd terraform
terraform init
terraform plan
terraform apply

# 4. Access the application
# The Route 53 domain will be output after terraform apply
```

## Prerequisites

- AWS Account with admin access
- Terraform >= 1.5
- AWS CLI v2 configured
- A registered domain in Route 53 (or use the ALB DNS directly)
- Git

## Estimated Costs

| Resource | Monthly Cost (approx.) |
|----------|----------------------|
| 4x t3.micro EC2 (primary) | $30 |
| 2x ALB | $36 |
| Aurora MySQL (primary + replica) | $58 |
| Aurora cross-region replica | $29 |
| Route 53 health checks | $2 |
| NAT Gateways | $65 |
| **Total** | **~$220/month** |

> **Tip**: Use t3.micro (free tier eligible) for practice. Tear down after learning!
