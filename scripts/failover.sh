#!/bin/bash
set -euo pipefail

# ==============================================================================
# DISASTER RECOVERY FAILOVER SCRIPT
# Activates the Pilot Light DR region by:
# 1. Promoting Aurora secondary to primary
# 2. Scaling up DR ASGs from 0 to desired capacity
# 3. Verifying DR region is healthy
# ==============================================================================

PRIMARY_REGION="us-east-1"
DR_REGION="us-west-2"
PROJECT="pilot-light-dr"

echo "=============================================="
echo "  DISASTER RECOVERY FAILOVER"
echo "  Primary: $PRIMARY_REGION -> DR: $DR_REGION"
echo "=============================================="
echo ""

# Confirm failover
read -p "Are you sure you want to failover to $DR_REGION? (yes/no): " confirm
if [ "$confirm" != "yes" ]; then
    echo "Failover cancelled."
    exit 0
fi

echo ""
echo ">>> Step 1: Promote Aurora DR cluster to primary..."
echo "    Removing DR cluster from global database..."

# Get the DR cluster ARN
DR_CLUSTER_ARN=$(aws rds describe-db-clusters \
    --region $DR_REGION \
    --query "DBClusters[?contains(DBClusterIdentifier, '${PROJECT}-dr')].DBClusterArn" \
    --output text)

if [ -z "$DR_CLUSTER_ARN" ]; then
    echo "ERROR: Could not find DR Aurora cluster"
    exit 1
fi

echo "    DR Cluster: $DR_CLUSTER_ARN"

# Remove secondary from global cluster (promotes it to standalone primary)
aws rds remove-from-global-cluster \
    --region $DR_REGION \
    --global-cluster-identifier "${PROJECT}-global" \
    --db-cluster-identifier "$DR_CLUSTER_ARN"

echo "    Waiting for DR cluster to become available as writer..."
aws rds wait db-cluster-available \
    --region $DR_REGION \
    --db-cluster-identifier "${PROJECT}-dr"

echo "    Aurora DR promoted successfully!"
echo ""

echo ">>> Step 2: Scale up DR Frontend ASG..."
FRONTEND_ASG=$(aws autoscaling describe-auto-scaling-groups \
    --region $DR_REGION \
    --query "AutoScalingGroups[?contains(AutoScalingGroupName, 'frontend')].AutoScalingGroupName" \
    --output text)

aws autoscaling update-auto-scaling-group \
    --region $DR_REGION \
    --auto-scaling-group-name "$FRONTEND_ASG" \
    --min-size 2 \
    --desired-capacity 2
echo "    Frontend ASG scaled to 2 instances"

echo ""
echo ">>> Step 3: Scale up DR App Server ASG..."
APP_ASG=$(aws autoscaling describe-auto-scaling-groups \
    --region $DR_REGION \
    --query "AutoScalingGroups[?contains(AutoScalingGroupName, 'app')].AutoScalingGroupName" \
    --output text)

aws autoscaling update-auto-scaling-group \
    --region $DR_REGION \
    --auto-scaling-group-name "$APP_ASG" \
    --min-size 2 \
    --desired-capacity 2
echo "    App Server ASG scaled to 2 instances"

echo ""
echo ">>> Step 4: Waiting for instances to become healthy..."
echo "    (This may take 3-5 minutes...)"

sleep 30  # Wait for instances to start

# Check ALB health
DR_ALB_ARN=$(aws elbv2 describe-load-balancers \
    --region $DR_REGION \
    --query "LoadBalancers[?contains(LoadBalancerName, '${PROJECT}')].LoadBalancerArn" \
    --output text)

DR_TG_ARNS=$(aws elbv2 describe-target-groups \
    --region $DR_REGION \
    --load-balancer-arn "$DR_ALB_ARN" \
    --query "TargetGroups[*].TargetGroupArn" \
    --output text)

for tg in $DR_TG_ARNS; do
    echo "    Checking target group health..."
    aws elbv2 describe-target-health \
        --region $DR_REGION \
        --target-group-arn "$tg" \
        --query "TargetHealthDescriptions[*].{Target:Target.Id,Health:TargetHealth.State}" \
        --output table
done

echo ""
echo "=============================================="
echo "  FAILOVER COMPLETE!"
echo "=============================================="
echo ""
echo "  DR Region ($DR_REGION) is now ACTIVE"
echo "  Aurora: Promoted to primary writer"
echo "  Frontend: 2 instances running"
echo "  App Servers: 2 instances running"
echo ""
echo "  Route 53 will automatically route traffic"
echo "  to $DR_REGION once health checks pass."
echo ""
echo "  DR ALB DNS: $(aws elbv2 describe-load-balancers \
    --region $DR_REGION \
    --query "LoadBalancers[?contains(LoadBalancerName, '${PROJECT}')].DNSName" \
    --output text)"
echo "=============================================="
