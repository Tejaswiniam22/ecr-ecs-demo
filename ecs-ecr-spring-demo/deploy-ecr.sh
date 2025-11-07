#!/bin/bash

# Simple ECR-only deployment script
# This pushes your image to ECR. Use deploy-to-ecs.sh for full ECS deployment

set -e

# Default configuration
AWS_REGION="${AWS_REGION:-us-east-1}"
ECR_REPO_NAME="${ECR_REPO_NAME:-ecr-ecs-spring-demo}"
IMAGE_TAG="${IMAGE_TAG:-latest}"

echo "🚀 ECR Deployment Script"
echo "========================="

# Get AWS Account ID
AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
if [ $? -ne 0 ]; then
    echo "❌ Error: Unable to get AWS account ID. Please check your AWS CLI configuration."
    exit 1
fi

echo "✅ AWS Account ID: $AWS_ACCOUNT_ID"
echo "✅ Region: $AWS_REGION"
echo "✅ Repository: $ECR_REPO_NAME"

# Step 1: Build the application
echo "🔨 Building Spring Boot application..."
mvn clean package -DskipTests
if [ $? -ne 0 ]; then
    echo "❌ Maven build failed"
    exit 1
fi

# Step 2: Create ECR repository if it doesn't exist
echo "📦 Ensuring ECR repository exists..."
aws ecr create-repository \
    --repository-name $ECR_REPO_NAME \
    --region $AWS_REGION \
    --image-scanning-configuration scanOnPush=true 2>/dev/null || echo "Repository already exists"

# Step 3: Login to ECR
echo "🔑 Logging into ECR..."
aws ecr get-login-password --region $AWS_REGION | docker login --username AWS --password-stdin $AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com
if [ $? -ne 0 ]; then
    echo "❌ ECR login failed"
    exit 1
fi

# Step 4: Build Docker image
echo "🐳 Building Docker image..."
docker build -t $ECR_REPO_NAME:$IMAGE_TAG .
if [ $? -ne 0 ]; then
    echo "❌ Docker build failed"
    exit 1
fi

# Step 5: Tag image for ECR
echo "🏷️  Tagging image for ECR..."
ECR_URI="$AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com/$ECR_REPO_NAME:$IMAGE_TAG"
docker tag $ECR_REPO_NAME:$IMAGE_TAG $ECR_URI

# Step 6: Push image to ECR
echo "⬆️  Pushing image to ECR..."
docker push $ECR_URI
if [ $? -ne 0 ]; then
    echo "❌ Docker push failed"
    exit 1
fi

echo ""
echo "✅ SUCCESS! Image pushed to ECR"
echo "📍 Image URI: $ECR_URI"
echo ""
echo "🔥 Next Steps:"
echo "1. For full ECS deployment with load balancer: ./deploy-to-ecs.sh"
echo "2. Or manually update your ECS service with this new image"
echo ""
echo "🌐 To deploy to ECS:"
echo "   ./deploy-to-ecs.sh"