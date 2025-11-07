#!/bin/bash

# Basic ECS Deployment without complex IAM requirements
# This creates a simple ECS task without CloudWatch logging

set -e

# Configuration
AWS_REGION="us-east-1"
ECR_REPO_NAME="ecr-ecs-spring-demo"
CLUSTER_NAME="spring-demo-cluster-basic"
SERVICE_NAME="spring-demo-service-basic"
TASK_FAMILY="spring-demo-task-basic"
SECURITY_GROUP_ID="sg-0fcf52470b3733a08"
AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
IMAGE_TAG="latest"

echo "🚀 Starting basic ECS deployment..."

# Get subnets
VPC_ID=$(aws ec2 describe-vpcs --filters "Name=is-default,Values=true" --query 'Vpcs[0].VpcId' --output text --region $AWS_REGION)
SUBNET_IDS=$(aws ec2 describe-subnets --filters "Name=vpc-id,Values=$VPC_ID" --query 'Subnets[*].SubnetId' --output text --region $AWS_REGION)
SUBNET_ARRAY=($SUBNET_IDS)
SUBNET_1=${SUBNET_ARRAY[0]}
SUBNET_2=${SUBNET_ARRAY[1]}

echo "Using subnets: $SUBNET_1, $SUBNET_2"

# Create ECS cluster
echo "🏗️ Creating ECS cluster..."
aws ecs create-cluster \
    --cluster-name $CLUSTER_NAME \
    --region $AWS_REGION || echo "Cluster already exists"

# Create basic task definition without execution role or logging
echo "📝 Creating basic task definition..."
IMAGE_URI="$AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com/$ECR_REPO_NAME:$IMAGE_TAG"

cat > basic-task-definition.json << EOF
{
  "family": "$TASK_FAMILY",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "256",
  "memory": "512",
  "containerDefinitions": [
    {
      "name": "spring-demo-container",
      "image": "$IMAGE_URI",
      "essential": true,
      "portMappings": [
        {
          "containerPort": 8080,
          "protocol": "tcp"
        }
      ],
      "environment": [
        {
          "name": "SERVER_PORT",
          "value": "8080"
        }
      ],
      "memory": 512,
      "cpu": 256
    }
  ]
}
EOF

# Register task definition
echo "📋 Registering task definition..."
aws ecs register-task-definition \
    --cli-input-json file://basic-task-definition.json \
    --region $AWS_REGION

# Create ECS Service
echo "🚀 Creating ECS Service..."
aws ecs create-service \
    --cluster $CLUSTER_NAME \
    --service-name $SERVICE_NAME \
    --task-definition $TASK_FAMILY \
    --desired-count 1 \
    --launch-type FARGATE \
    --platform-version LATEST \
    --network-configuration "awsvpcConfiguration={subnets=[$SUBNET_1,$SUBNET_2],securityGroups=[$SECURITY_GROUP_ID],assignPublicIp=ENABLED}" \
    --region $AWS_REGION || \
aws ecs update-service \
    --cluster $CLUSTER_NAME \
    --service $SERVICE_NAME \
    --task-definition $TASK_FAMILY \
    --desired-count 1 \
    --region $AWS_REGION

echo ""
echo "✅ Basic ECS deployment initiated!"
echo "⏳ Waiting for task to start..."
sleep 45

# Get public IP
echo "🔍 Getting public IP of running task..."
TASK_ARNS=$(aws ecs list-tasks \
    --cluster $CLUSTER_NAME \
    --service-name $SERVICE_NAME \
    --desired-status RUNNING \
    --query 'taskArns[0]' \
    --output text \
    --region $AWS_REGION)

if [ "$TASK_ARNS" != "None" ] && [ ! -z "$TASK_ARNS" ]; then
    echo "Found running task: $TASK_ARNS"
    
    # Get ENI ID
    ENI_ID=$(aws ecs describe-tasks \
        --cluster $CLUSTER_NAME \
        --tasks $TASK_ARNS \
        --query 'tasks[0].attachments[0].details[?name==`networkInterfaceId`].value' \
        --output text \
        --region $AWS_REGION)
    
    if [ ! -z "$ENI_ID" ] && [ "$ENI_ID" != "None" ]; then
        # Get public IP
        PUBLIC_IP=$(aws ec2 describe-network-interfaces \
            --network-interface-ids $ENI_ID \
            --query 'NetworkInterfaces[0].Association.PublicIp' \
            --output text \
            --region $AWS_REGION)
        
        if [ ! -z "$PUBLIC_IP" ] && [ "$PUBLIC_IP" != "None" ]; then
            echo ""
            echo "🎉 SUCCESS! Your application is running at:"
            echo "🌐 http://$PUBLIC_IP:8080/"
            echo ""
            echo "Testing the endpoint..."
            sleep 10
            RESPONSE=$(curl -s http://$PUBLIC_IP:8080/ || echo "Still starting...")
            echo "Response: $RESPONSE"
        else
            echo "⚠️ No public IP found yet. Check the ECS console."
        fi
    else
        echo "⚠️ No ENI found yet. Check the ECS console."
    fi
else
    echo "⚠️ No running tasks found. Checking for issues..."
    
    # Check for stopped tasks
    STOPPED_TASKS=$(aws ecs list-tasks \
        --cluster $CLUSTER_NAME \
        --service-name $SERVICE_NAME \
        --desired-status STOPPED \
        --query 'taskArns' \
        --output text \
        --region $AWS_REGION)
    
    if [ ! -z "$STOPPED_TASKS" ]; then
        echo "Found stopped tasks - there may be an issue with the task definition or image."
    fi
fi

echo ""
echo "📊 Check the ECS console: https://console.aws.amazon.com/ecs/"