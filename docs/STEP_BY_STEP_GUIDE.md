# Step-by-Step Deployment Guide

## AWS Pilot Light Disaster Recovery Architecture

This guide walks you through deploying the complete architecture from your diagram.

---

## PHASE 1: Prerequisites (Local Machine Setup)

### Step 1.1: Install Required Tools

```bash
# Install AWS CLI v2
# Download from: https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html

# Install Terraform
# Download from: https://developer.hashicorp.com/terraform/downloads
# Or using chocolatey on Windows:
choco install terraform

# Verify installations
aws --version
terraform --version
```

### Step 1.2: Configure AWS Credentials

```bash
# Configure your AWS credentials
aws configure
# Enter:
#   AWS Access Key ID: <your-key>
#   AWS Secret Access Key: <your-secret>
#   Default region: us-east-1
#   Output format: json

# Verify access
aws sts get-caller-identity
```

### Step 1.3: Create SSH Key Pairs in Both Regions

```bash
# Create key pair in primary region (us-east-1)
aws ec2 create-key-pair \
    --key-name pilot-light-key \
    --region us-east-1 \
    --query 'KeyMaterial' \
    --output text > pilot-light-key-useast1.pem

# Create key pair in DR region (us-west-2)
aws ec2 create-key-pair \
    --key-name pilot-light-key \
    --region us-west-2 \
    --query 'KeyMaterial' \
    --output text > pilot-light-key-uswest2.pem

# Set permissions (Linux/Mac)
chmod 400 pilot-light-key-*.pem
```

---

## PHASE 2: Understanding the Architecture

```
Your architecture diagram shows:

┌─────────────────────────────────────────────────────────────────────┐
│                         ROUTE 53 (Failover)                        │
│                    Active ──────── Inactive                        │
└────────┬───────────────────────────────────┬───────────────────────┘
         │                                   │
    PRIMARY REGION                      DR REGION
    (us-east-1)                        (us-west-2)
         │                                   │
    ┌────▼────┐                        ┌─────▼────┐
    │   VPC    │                        │   VPC    │
    │          │                        │          │
    │ ┌──────┐ │                        │ ┌──────┐ │
    │ │  ALB │ │                        │ │  ALB │ │ (pre-configured)
    │ └──┬───┘ │                        │ └──┬───┘ │
    │    │     │                        │    │     │
    │ ┌──▼───────┐                      │ ┌──▼───────┐
    │ │ Frontend  │ AZ-a  AZ-b          │ │ Frontend  │ AZ-a  AZ-b
    │ │  ASG      │ [fe] [fe]           │ │  ASG      │ [--] [--]
    │ └──┬───────┘                      │ └──┬───────┘  (0 instances)
    │    │                              │    │
    │ ┌──▼───────┐                      │ ┌──▼───────┐
    │ │ App Srv   │ AZ-a  AZ-b         │ │ App Srv   │ AZ-a  AZ-b
    │ │  ASG      │ [app] [app]         │ │  ASG      │ [--] [--]
    │ └──┬───────┘                      │ └──┬───────┘  (0 instances)
    │    │                              │    │
    │ ┌──▼──────────────┐              │ ┌──▼──────────────┐
    │ │ Aurora Primary   │              │ │ Aurora Replica   │
    │ │ Writer + Reader  │◄── async ──►│ │ (Read-only)     │
    │ │ Shared Storage   │ replication  │ │ + Snapshot       │
    │ └─────────────────┘              │ └─────────────────┘
    └───────────────────┘              └───────────────────┘
```

### Key Concepts:

| Concept | Explanation |
|---------|-------------|
| **Pilot Light** | DR infrastructure exists but no compute is running (instances = 0). Like a pilot light on a gas heater - ready to ignite. |
| **Route 53 Failover** | DNS automatically switches from primary ALB to DR ALB when health check fails. |
| **Aurora Global DB** | Data is replicated async (< 1 sec lag) to DR region. DR has read-only replica. |
| **ASG min=0** | DR Auto Scaling groups are configured but have 0 running instances. During failover, min is set to 2+. |

### Cost Savings vs Other DR Strategies:

| Strategy | Running Cost | RTO | RPO |
|----------|-------------|-----|-----|
| **Backup & Restore** | $ (cheapest) | Hours | Hours |
| **Pilot Light (This)** | $$ | 10-30 min | ~1 sec |
| **Warm Standby** | $$$ | Minutes | ~1 sec |
| **Active-Active** | $$$$ | Near-zero | Near-zero |

---

## PHASE 3: Deploy with Terraform

### Step 3.1: Prepare Terraform Configuration

```bash
# Navigate to terraform directory
cd "D:/new aws deployment project/terraform"

# Copy and edit variables
cp terraform.tfvars.example terraform.tfvars

# Edit terraform.tfvars with your values:
# - Set db_password to a strong password
# - Set key_name to "pilot-light-key"
# - Optionally set domain_name and hosted_zone_id
```

### Step 3.2: Initialize Terraform

```bash
terraform init

# Expected output:
# Initializing modules...
# Initializing provider plugins...
# Terraform has been successfully initialized!
```

### Step 3.3: Plan the Deployment

```bash
terraform plan -out=tfplan

# This shows you EVERYTHING that will be created:
# ~40+ resources across 2 regions including:
# - 2 VPCs (with subnets, NAT gateways, route tables)
# - 2 ALBs (with target groups and listeners)
# - 4 Auto Scaling groups (2 per region)
# - 4 Launch templates
# - 1 Aurora Global Database (with clusters in both regions)
# - Security groups, IAM roles, etc.
```

### Step 3.4: Apply (Deploy Everything)

```bash
terraform apply tfplan

# This takes 15-25 minutes (Aurora is the slowest part)
# Watch for the outputs at the end!
```

### Step 3.5: Verify Deployment

```bash
# Get the ALB DNS from output
terraform output primary_alb_dns

# Open in browser:
# http://<primary-alb-dns-name>

# Check Aurora status
aws rds describe-global-clusters \
    --query "GlobalClusters[*].{ID:GlobalClusterIdentifier,Status:Status}" \
    --output table

# Check ASG instances
aws autoscaling describe-auto-scaling-groups \
    --region us-east-1 \
    --query "AutoScalingGroups[*].{Name:AutoScalingGroupName,Desired:DesiredCapacity,Running:Instances[?LifecycleState=='InService'] | length(@)}" \
    --output table

aws autoscaling describe-auto-scaling-groups \
    --region us-west-2 \
    --query "AutoScalingGroups[*].{Name:AutoScalingGroupName,Desired:DesiredCapacity,Running:Instances[?LifecycleState=='InService'] | length(@)}" \
    --output table
```

---

## PHASE 4: Testing the Application

### Step 4.1: Access the Frontend

```
Open browser: http://<primary-alb-dns>
You should see:
- The CloudApp DR landing page
- System Health Dashboard showing all green
- Product catalog with sample products
```

### Step 4.2: Test API Endpoints

```bash
ALB_DNS=$(terraform output -raw primary_alb_dns)

# Health check
curl http://$ALB_DNS/api/health | jq .

# Get products
curl http://$ALB_DNS/api/products | jq .

# Add a product
curl -X POST http://$ALB_DNS/api/products \
    -H "Content-Type: application/json" \
    -d '{"name": "Test Product", "price": 99.99, "category": "electronics"}'

# Verify the product was saved to Aurora
curl http://$ALB_DNS/api/products | jq .
```

### Step 4.3: Verify Cross-Region Replication

```bash
# Check Aurora replication lag
aws rds describe-db-clusters \
    --region us-west-2 \
    --db-cluster-identifier pilot-light-dr-dr \
    --query "DBClusters[0].{Status:Status,ReplicationLag:ReaderEndpoint}" \
    --output table
```

---

## PHASE 5: Disaster Recovery Failover

### Step 5.1: Simulate Primary Failure

```bash
# Option A: Run the failover script
chmod +x scripts/failover.sh
./scripts/failover.sh

# Option B: Manual failover steps (see below)
```

### Step 5.2: Manual Failover Steps

```bash
# 1. Promote Aurora DR to writer
aws rds remove-from-global-cluster \
    --region us-west-2 \
    --global-cluster-identifier pilot-light-dr-global \
    --db-cluster-identifier <dr-cluster-arn>

# 2. Scale up DR frontend ASG
aws autoscaling update-auto-scaling-group \
    --region us-west-2 \
    --auto-scaling-group-name <frontend-asg-name> \
    --min-size 2 --desired-capacity 2

# 3. Scale up DR app server ASG
aws autoscaling update-auto-scaling-group \
    --region us-west-2 \
    --auto-scaling-group-name <app-asg-name> \
    --min-size 2 --desired-capacity 2

# 4. Wait for instances to be healthy (3-5 minutes)
# Route 53 automatically fails over when DR ALB becomes healthy
```

### Step 5.3: Verify DR is Active

```bash
DR_ALB=$(terraform output -raw dr_alb_dns)

# Check health
curl http://$DR_ALB/api/health | jq .
# Should show region: us-west-2

# Verify products are available (data replicated from Aurora)
curl http://$DR_ALB/api/products | jq .
```

---

## PHASE 6: Cleanup (Destroy Resources)

```bash
# IMPORTANT: This deletes ALL resources to stop billing

cd terraform

# First, scale DR ASGs back to 0 (if failover was triggered)
aws autoscaling update-auto-scaling-group \
    --region us-west-2 \
    --auto-scaling-group-name <frontend-asg-name> \
    --min-size 0 --desired-capacity 0

aws autoscaling update-auto-scaling-group \
    --region us-west-2 \
    --auto-scaling-group-name <app-asg-name> \
    --min-size 0 --desired-capacity 0

# Destroy everything
terraform destroy

# Type "yes" to confirm
# This takes 10-15 minutes
```

---

## Architecture Component Deep-Dive

### VPC Design (Per Region)

```
VPC (10.0.0.0/16 or 10.1.0.0/16)
├── Public Subnets (ALB, NAT Gateway)
│   ├── AZ-a: 10.0.1.0/24
│   └── AZ-b: 10.0.2.0/24
├── Private Subnets (Frontend + App Servers)
│   ├── AZ-a: 10.0.10.0/24
│   └── AZ-b: 10.0.20.0/24
└── Database Subnets (Aurora)
    ├── AZ-a: 10.0.100.0/24
    └── AZ-b: 10.0.200.0/24
```

### Security Group Chain

```
Internet → ALB SG (80/443) → Frontend SG (80 from ALB) → App SG (3000 from Frontend) → Aurora SG (3306 from App)
```

### Traffic Flow

```
1. User request → Route 53 DNS → Primary ALB (public subnet)
2. ALB routes:
   - /* → Frontend Target Group (port 80) → Nginx serving static files
   - /api/* → App Target Group (port 3000) → Node.js Express API
3. App Server → Aurora Primary (port 3306) → Read/Write
4. Aurora Primary → Async replication → Aurora DR Replica
```

### Auto Scaling Configuration

| ASG | Primary Region | DR Region |
|-----|---------------|-----------|
| Frontend | min=2, max=4, desired=2 | min=0, max=4, desired=0 |
| App Server | min=2, max=4, desired=2 | min=0, max=4, desired=0 |
| Scale Policy | Target: 70% CPU | Same (activates after failover) |

---

## Troubleshooting

### Common Issues

| Issue | Cause | Fix |
|-------|-------|-----|
| ALB returns 502 | Instances not yet healthy | Wait 3-5 min for health checks |
| Cannot reach API | Security group misconfigured | Check SG allows port 3000 from ALB |
| DB connection failed | Wrong endpoint or SG | Verify Aurora endpoint and SG rules |
| Terraform destroy fails | Aurora global DB dependencies | Remove secondary from global cluster first |
| Instances failing health check | User data script error | Check `/var/log/cloud-init-output.log` |

### Useful Commands

```bash
# Check EC2 instance logs
aws ssm start-session --target <instance-id>
cat /var/log/cloud-init-output.log

# Check ALB target health
aws elbv2 describe-target-health --target-group-arn <tg-arn>

# Check Aurora cluster status
aws rds describe-db-clusters --query "DBClusters[*].{ID:DBClusterIdentifier,Status:Status}"

# View all ASG instances
aws autoscaling describe-auto-scaling-instances --query "AutoScalingInstances[*].{ID:InstanceId,ASG:AutoScalingGroupName,AZ:AvailabilityZone,Health:HealthStatus}"
```
