#!/bin/bash

# Complete ECS Deployment Script
# This script creates the ECS infrastructure and deploys the service

set -e  # Exit on any error

# Configuration - MODIFY THESE VALUES FOR YOUR SETUP
AWS_REGION="us-east-1"
ECR_REPO_NAME="ecr-ecs-spring-demo"
CLUSTER_NAME="spring-demo-cluster"
SERVICE_NAME="spring-demo-service"
TASK_FAMILY="spring-demo-task"
SECURITY_GROUP_NAME="spring-demo-sg"
TARGET_GROUP_NAME="spring-demo-tg"
LOAD_BALANCER_NAME="spring-demo-alb"
AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
IMAGE_TAG="latest"

echo "🚀 Starting complete ECS deployment..."

# Get VPC ID (using default VPC)
VPC_ID=$(aws ec2 describe-vpcs --filters "Name=is-default,Values=true" --query 'Vpcs[0].VpcId' --output text --region $AWS_REGION)
echo "Using VPC: $VPC_ID"

# Get subnets
SUBNET_IDS=$(aws ec2 describe-subnets --filters "Name=vpc-id,Values=$VPC_ID" --query 'Subnets[*].SubnetId' --output text --region $AWS_REGION)
SUBNET_ARRAY=($SUBNET_IDS)
SUBNET_1=${SUBNET_ARRAY[0]}
SUBNET_2=${SUBNET_ARRAY[1]}
echo "Using subnets: $SUBNET_1, $SUBNET_2"

# Step 1: Create ECS cluster
echo "🏗️ Creating ECS cluster..."
aws ecs create-cluster \
    --cluster-name $CLUSTER_NAME \
    --region $AWS_REGION || echo "Cluster already exists"

# Step 2: Create security group
echo "🔒 Creating security group..."
SECURITY_GROUP_ID=$(aws ec2 create-security-group \
    --group-name $SECURITY_GROUP_NAME \
    --description "Security group for Spring Demo ECS tasks" \
    --vpc-id $VPC_ID \
    --query 'GroupId' \
    --output text \
    --region $AWS_REGION 2>/dev/null || \
    aws ec2 describe-security-groups \
        --group-names $SECURITY_GROUP_NAME \
        --query 'SecurityGroups[0].GroupId' \
        --output text \
        --region $AWS_REGION)

echo "Security Group ID: $SECURITY_GROUP_ID"

# Add inbound rules to security group
echo "📝 Adding security group rules..."
aws ec2 authorize-security-group-ingress \
    --group-id $SECURITY_GROUP_ID \
    --protocol tcp \
    --port 8080 \
    --cidr 0.0.0.0/0 \
    --region $AWS_REGION || echo "Rule already exists"

aws ec2 authorize-security-group-ingress \
    --group-id $SECURITY_GROUP_ID \
    --protocol tcp \
    --port 80 \
    --cidr 0.0.0.0/0 \
    --region $AWS_REGION || echo "Rule already exists"

# Step 3: Create Application Load Balancer
echo "⚖️ Creating Application Load Balancer..."
ALB_ARN=$(aws elbv2 create-load-balancer \
    --name $LOAD_BALANCER_NAME \
    --subnets $SUBNET_1 $SUBNET_2 \
    --security-groups $SECURITY_GROUP_ID \
    --scheme internet-facing \
    --type application \
    --ip-address-type ipv4 \
    --query 'LoadBalancers[0].LoadBalancerArn' \
    --output text \
    --region $AWS_REGION 2>/dev/null || \
    aws elbv2 describe-load-balancers \
        --names $LOAD_BALANCER_NAME \
        --query 'LoadBalancers[0].LoadBalancerArn' \
        --output text \
        --region $AWS_REGION)

echo "Load Balancer ARN: $ALB_ARN"

# Get Load Balancer DNS name
ALB_DNS=$(aws elbv2 describe-load-balancers \
    --load-balancer-arns $ALB_ARN \
    --query 'LoadBalancers[0].DNSName' \
    --output text \
    --region $AWS_REGION)

echo "Load Balancer DNS: $ALB_DNS"

# Step 4: Create Target Group
echo "🎯 Creating Target Group..."
TARGET_GROUP_ARN=$(aws elbv2 create-target-group \
    --name $TARGET_GROUP_NAME \
    --protocol HTTP \
    --port 8080 \
    --vpc-id $VPC_ID \
    --target-type ip \
    --health-check-path "/" \
    --health-check-interval-seconds 30 \
    --health-check-timeout-seconds 5 \
    --healthy-threshold-count 2 \
    --unhealthy-threshold-count 2 \
    --query 'TargetGroups[0].TargetGroupArn' \
    --output text \
    --region $AWS_REGION 2>/dev/null || \
    aws elbv2 describe-target-groups \
        --names $TARGET_GROUP_NAME \
        --query 'TargetGroups[0].TargetGroupArn' \
        --output text \
        --region $AWS_REGION)

echo "Target Group ARN: $TARGET_GROUP_ARN"

# Step 5: Create Load Balancer Listener
echo "👂 Creating Load Balancer Listener..."
aws elbv2 create-listener \
    --load-balancer-arn $ALB_ARN \
    --protocol HTTP \
    --port 80 \
    --default-actions Type=forward,TargetGroupArn=$TARGET_GROUP_ARN \
    --region $AWS_REGION || echo "Listener already exists"

# Step 6: Update task definition with current image URI
echo "📝 Updating task definition..."
IMAGE_URI="$AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com/$ECR_REPO_NAME:$IMAGE_TAG"

# Replace placeholders in task definition
sed "s|{{IMAGE_URI}}|$IMAGE_URI|g; s|{{AWS_REGION}}|$AWS_REGION|g; s|{{AWS_ACCOUNT_ID}}|$AWS_ACCOUNT_ID|g" task-definition-template.json > task-definition-updated.json

# Register the task definition
echo "📋 Registering task definition..."
TASK_DEFINITION_ARN=$(aws ecs register-task-definition \
    --cli-input-json file://task-definition-updated.json \
    --query 'taskDefinition.taskDefinitionArn' \
    --output text \
    --region $AWS_REGION)

echo "Task Definition ARN: $TASK_DEFINITION_ARN"

# Step 7: Create ECS Service
echo "🚀 Creating ECS Service..."
aws ecs create-service \
    --cluster $CLUSTER_NAME \
    --service-name $SERVICE_NAME \
    --task-definition $TASK_FAMILY \
    --desired-count 2 \
    --launch-type FARGATE \
    --platform-version LATEST \
    --network-configuration "awsvpcConfiguration={subnets=[$SUBNET_1,$SUBNET_2],securityGroups=[$SECURITY_GROUP_ID],assignPublicIp=ENABLED}" \
    --load-balancers "targetGroupArn=$TARGET_GROUP_ARN,containerName=spring-demo-container,containerPort=8080" \
    --region $AWS_REGION || \
aws ecs update-service \
    --cluster $CLUSTER_NAME \
    --service $SERVICE_NAME \
    --task-definition $TASK_FAMILY \
    --desired-count 2 \
    --region $AWS_REGION

echo ""
echo "✅ Deployment completed!"
echo "🌐 Your application will be available at: http://$ALB_DNS"
echo ""
echo "⏳ It may take a few minutes for the service to be fully available."
echo "📊 Check the ECS console for deployment status: https://console.aws.amazon.com/ecs/"
echo ""
echo "🔍 To check service status:"
echo "aws ecs describe-services --cluster $CLUSTER_NAME --services $SERVICE_NAME --region $AWS_REGION"