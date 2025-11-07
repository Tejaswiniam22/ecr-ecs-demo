#!/bin/bash

# Simplified ECS Deployment without Load Balancer
# This creates ECS tasks with public IPs for direct access

set -e  # Exit on any error

# Configuration
AWS_REGION="us-east-1"
ECR_REPO_NAME="ecr-ecs-spring-demo"
CLUSTER_NAME="spring-demo-cluster"
SERVICE_NAME="spring-demo-service"
TASK_FAMILY="spring-demo-task"
SECURITY_GROUP_NAME="spring-demo-sg"
AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
IMAGE_TAG="latest"

echo "🚀 Starting ECS deployment (without load balancer)..."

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

# Step 2: Get existing security group or use the one we created
echo "🔒 Getting security group..."
SECURITY_GROUP_ID="sg-0fcf52470b3733a08"
echo "Using Security Group ID: $SECURITY_GROUP_ID"

# Step 3: Create CloudWatch log group
echo "📝 Creating CloudWatch log group..."
aws logs create-log-group \
    --log-group-name /ecs/spring-demo-task \
    --region $AWS_REGION || echo "Log group already exists"

# Step 4: Update task definition with current image URI
echo "📝 Updating task definition..."
IMAGE_URI="$AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com/$ECR_REPO_NAME:$IMAGE_TAG"

# Create a simple task definition without load balancer requirements
cat > simple-task-definition.json << EOF
{
  "family": "spring-demo-task",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "256",
  "memory": "512",
  "executionRoleArn": "arn:aws:iam::$AWS_ACCOUNT_ID:role/ecsTaskExecutionRole",
  "containerDefinitions": [
    {
      "name": "spring-demo-container",
      "image": "$IMAGE_URI",
      "essential": true,
      "portMappings": [
        {
          "containerPort": 8080,
          "hostPort": 8080,
          "protocol": "tcp"
        }
      ],
      "logConfiguration": {
        "logDriver": "awslogs",
        "options": {
          "awslogs-group": "/ecs/spring-demo-task",
          "awslogs-region": "$AWS_REGION",
          "awslogs-stream-prefix": "ecs"
        }
      },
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

# Register the task definition
echo "📋 Registering task definition..."
TASK_DEFINITION_ARN=$(aws ecs register-task-definition \
    --cli-input-json file://simple-task-definition.json \
    --query 'taskDefinition.taskDefinitionArn' \
    --output text \
    --region $AWS_REGION)

echo "Task Definition ARN: $TASK_DEFINITION_ARN"

# Step 5: Create ECS Service without load balancer
echo "🚀 Creating ECS Service..."
aws ecs create-service \
    --cluster $CLUSTER_NAME \
    --service-name $SERVICE_NAME \
    --task-definition $TASK_FAMILY \
    --desired-count 2 \
    --launch-type FARGATE \
    --platform-version LATEST \
    --network-configuration "awsvpcConfiguration={subnets=[$SUBNET_1,$SUBNET_2],securityGroups=[$SECURITY_GROUP_ID],assignPublicIp=ENABLED}" \
    --region $AWS_REGION || \
aws ecs update-service \
    --cluster $CLUSTER_NAME \
    --service $SERVICE_NAME \
    --task-definition $TASK_FAMILY \
    --desired-count 2 \
    --region $AWS_REGION

echo ""
echo "✅ ECS Deployment completed!"
echo ""
echo "⏳ Waiting for tasks to start (this may take a few minutes)..."
sleep 30

# Get public IPs of running tasks
echo "🔍 Getting public IPs of running tasks..."
TASK_ARNS=$(aws ecs list-tasks \
    --cluster $CLUSTER_NAME \
    --service-name $SERVICE_NAME \
    --desired-status RUNNING \
    --query 'taskArns' \
    --output text \
    --region $AWS_REGION)

if [ ! -z "$TASK_ARNS" ]; then
    echo ""
    echo "📍 Your application is running on the following public IPs:"
    for task_arn in $TASK_ARNS; do
        # Get ENI ID from task details
        ENI_ID=$(aws ecs describe-tasks \
            --cluster $CLUSTER_NAME \
            --tasks $task_arn \
            --query 'tasks[0].attachments[0].details[?name==`networkInterfaceId`].value' \
            --output text \
            --region $AWS_REGION)
        
        if [ ! -z "$ENI_ID" ]; then
            # Get public IP from ENI
            PUBLIC_IP=$(aws ec2 describe-network-interfaces \
                --network-interface-ids $ENI_ID \
                --query 'NetworkInterfaces[0].Association.PublicIp' \
                --output text \
                --region $AWS_REGION)
            
            if [ ! -z "$PUBLIC_IP" ] && [ "$PUBLIC_IP" != "None" ]; then
                echo "🌐 http://$PUBLIC_IP:8080/"
            fi
        fi
    done
else
    echo "⚠️ No running tasks found yet. Please wait a few more minutes and check the ECS console."
fi

echo ""
echo "📊 Check the ECS console for deployment status: https://console.aws.amazon.com/ecs/"
echo ""
echo "🔍 To check service status:"
echo "aws ecs describe-services --cluster $CLUSTER_NAME --services $SERVICE_NAME --region $AWS_REGION"
echo ""
echo "🔄 To get public IPs later, run:"
echo "aws ecs list-tasks --cluster $CLUSTER_NAME --service-name $SERVICE_NAME --desired-status RUNNING --region $AWS_REGION"