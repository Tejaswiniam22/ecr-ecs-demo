#!/bin/bash

# AWS ECR and ECS Deployment Script for Spring Boot Application
# This script will build, tag, push to ECR, and deploy to ECS

set -e  # Exit on any error

# Configuration - MODIFY THESE VALUES FOR YOUR SETUP
AWS_REGION="us-east-1"
ECR_REPO_NAME="ecr-ecs-spring-demo"
CLUSTER_NAME="spring-demo-cluster"
SERVICE_NAME="spring-demo-service"
TASK_FAMILY="spring-demo-task"
AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
IMAGE_TAG="latest"

echo "🚀 Starting AWS ECR and ECS deployment..."
echo "AWS Account ID: $AWS_ACCOUNT_ID"
echo "Region: $AWS_REGION"
echo "ECR Repository: $ECR_REPO_NAME"

# Step 1: Create ECR repository if it doesn't exist
echo "📦 Creating ECR repository (if it doesn't exist)..."
aws ecr create-repository \
    --repository-name $ECR_REPO_NAME \
    --region $AWS_REGION || echo "Repository already exists"

# Step 2: Get ECR login token
echo "🔑 Logging into ECR..."
aws ecr get-login-password --region $AWS_REGION | docker login --username AWS --password-stdin $AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com

# Step 3: Build Docker image
echo "🔨 Building Docker image..."
docker build -t $ECR_REPO_NAME:$IMAGE_TAG .

# Step 4: Tag image for ECR
echo "🏷️ Tagging image for ECR..."
docker tag $ECR_REPO_NAME:$IMAGE_TAG $AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com/$ECR_REPO_NAME:$IMAGE_TAG

# Step 5: Push image to ECR
echo "⬆️ Pushing image to ECR..."
docker push $AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com/$ECR_REPO_NAME:$IMAGE_TAG

echo "✅ Docker image successfully pushed to ECR!"
echo "Image URI: $AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com/$ECR_REPO_NAME:$IMAGE_TAG"

echo ""
echo "🔥 Next steps for ECS deployment:"
echo "1. Create an ECS cluster: aws ecs create-cluster --cluster-name $CLUSTER_NAME"
echo "2. Register the task definition using the task-definition.json file"
echo "3. Create an ECS service"
echo ""
echo "Check the deploy-to-ecs.sh script for automated ECS deployment!"