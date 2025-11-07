# 🚀 AWS ECR + ECS Deployment Guide

## Spring Boot Application: "Welcome to AWS ECR-ECS Page"

This guide will help you deploy the Spring Boot application to AWS using ECR (Elastic Container Registry) and ECS (Elastic Container Service).

## 📋 Prerequisites

1. **AWS CLI installed and configured**
   ```bash
   aws configure
   ```
   Ensure you have:
   - AWS Access Key ID
   - AWS Secret Access Key
   - Default region (recommended: us-east-1)

2. **Docker installed and running**
   ```bash
   docker --version
   ```

3. **Required AWS permissions**:
   - ECR full access
   - ECS full access
   - IAM role creation
   - VPC and security group management
   - Application Load Balancer management

## 🎯 Application Details

- **Endpoint**: `/` 
- **Response**: "Welcome to AWS ECR-ECS Page"
- **Port**: 8080
- **Technology**: Java 21 + Spring Boot 3.2.0

## 🚀 Quick Deployment (Automated)

### Option 1: Complete Automated Deployment

```bash
# Make scripts executable
chmod +x deploy-to-aws.sh deploy-to-ecs.sh

# Step 1: Build and push to ECR
./deploy-to-aws.sh

# Step 2: Deploy to ECS with Load Balancer
./deploy-to-ecs.sh
```

### Option 2: Manual Step-by-Step Deployment

## 📦 Step 1: Build and Test Application Locally

```bash
# Build the application
mvn clean package -DskipTests

# Test locally
java -jar target/ecr-ecs-spring-demo-1.0.0.jar

# Test the endpoint (in another terminal)
curl http://localhost:8080/
# Expected: "Welcome to AWS ECR-ECS Page"
```

## 🐳 Step 2: Build and Test Docker Image

```bash
# Build Docker image
docker build -t ecr-ecs-spring-demo .

# Run container locally
docker run -p 8080:8080 ecr-ecs-spring-demo

# Test the containerized app
curl http://localhost:8080/
# Expected: "Welcome to AWS ECR-ECS Page"
```

## ☁️ Step 3: Push to AWS ECR

### 3.1 Create ECR Repository
```bash
aws ecr create-repository --repository-name ecr-ecs-spring-demo --region us-east-1
```

### 3.2 Get Login Token and Login
```bash
aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin YOUR_ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com
```

### 3.3 Tag and Push Image
```bash
# Get your AWS Account ID
AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

# Tag the image
docker tag ecr-ecs-spring-demo:latest $AWS_ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/ecr-ecs-spring-demo:latest

# Push the image
docker push $AWS_ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/ecr-ecs-spring-demo:latest
```

## 🏗️ Step 4: Set Up ECS Infrastructure

### 4.1 Create ECS Cluster
```bash
aws ecs create-cluster --cluster-name spring-demo-cluster --region us-east-1
```

### 4.2 Create CloudWatch Log Group
```bash
aws logs create-log-group --log-group-name /ecs/spring-demo-task --region us-east-1
```

### 4.3 Create ECS Task Execution Role (if not exists)
```bash
# Create trust policy file
cat > trust-policy.json << EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Service": "ecs-tasks.amazonaws.com"
      },
      "Action": "sts:AssumeRole"
    }
  ]
}
EOF

# Create the role
aws iam create-role \
    --role-name ecsTaskExecutionRole \
    --assume-role-policy-document file://trust-policy.json

# Attach the managed policy
aws iam attach-role-policy \
    --role-name ecsTaskExecutionRole \
    --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy
```

## 📋 Step 5: Register Task Definition

### 5.1 Update Task Definition
Edit `task-definition.json` and replace `REPLACE_WITH_YOUR_ECR_URI` with your actual ECR URI:

```json
"image": "YOUR_ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/ecr-ecs-spring-demo:latest"
```

### 5.2 Register Task Definition
```bash
aws ecs register-task-definition \
    --cli-input-json file://task-definition.json \
    --region us-east-1
```

## ⚖️ Step 6: Create Application Load Balancer

### 6.1 Get VPC and Subnet Information
```bash
# Get default VPC ID
VPC_ID=$(aws ec2 describe-vpcs --filters "Name=is-default,Values=true" --query 'Vpcs[0].VpcId' --output text --region us-east-1)

# Get subnet IDs
SUBNET_IDS=$(aws ec2 describe-subnets --filters "Name=vpc-id,Values=$VPC_ID" --query 'Subnets[*].SubnetId' --output text --region us-east-1)
```

### 6.2 Create Security Group
```bash
# Create security group
SECURITY_GROUP_ID=$(aws ec2 create-security-group \
    --group-name spring-demo-sg \
    --description "Security group for Spring Demo" \
    --vpc-id $VPC_ID \
    --query 'GroupId' \
    --output text \
    --region us-east-1)

# Add inbound rules
aws ec2 authorize-security-group-ingress \
    --group-id $SECURITY_GROUP_ID \
    --protocol tcp \
    --port 80 \
    --cidr 0.0.0.0/0 \
    --region us-east-1

aws ec2 authorize-security-group-ingress \
    --group-id $SECURITY_GROUP_ID \
    --protocol tcp \
    --port 8080 \
    --cidr 0.0.0.0/0 \
    --region us-east-1
```

### 6.3 Create Application Load Balancer
```bash
# Create ALB
ALB_ARN=$(aws elbv2 create-load-balancer \
    --name spring-demo-alb \
    --subnets $SUBNET_IDS \
    --security-groups $SECURITY_GROUP_ID \
    --scheme internet-facing \
    --query 'LoadBalancers[0].LoadBalancerArn' \
    --output text \
    --region us-east-1)

# Create target group
TARGET_GROUP_ARN=$(aws elbv2 create-target-group \
    --name spring-demo-tg \
    --protocol HTTP \
    --port 8080 \
    --vpc-id $VPC_ID \
    --target-type ip \
    --health-check-path "/" \
    --query 'TargetGroups[0].TargetGroupArn' \
    --output text \
    --region us-east-1)

# Create listener
aws elbv2 create-listener \
    --load-balancer-arn $ALB_ARN \
    --protocol HTTP \
    --port 80 \
    --default-actions Type=forward,TargetGroupArn=$TARGET_GROUP_ARN \
    --region us-east-1
```

## 🚀 Step 7: Create ECS Service

```bash
# Create ECS service
aws ecs create-service \
    --cluster spring-demo-cluster \
    --service-name spring-demo-service \
    --task-definition spring-demo-task \
    --desired-count 2 \
    --launch-type FARGATE \
    --platform-version LATEST \
    --network-configuration "awsvpcConfiguration={subnets=[$SUBNET_IDS],securityGroups=[$SECURITY_GROUP_ID],assignPublicIp=ENABLED}" \
    --load-balancers "targetGroupArn=$TARGET_GROUP_ARN,containerName=spring-demo-container,containerPort=8080" \
    --region us-east-1
```

## 🌐 Step 8: Get Public URL

```bash
# Get Load Balancer DNS name
ALB_DNS=$(aws elbv2 describe-load-balancers \
    --load-balancer-arns $ALB_ARN \
    --query 'LoadBalancers[0].DNSName' \
    --output text \
    --region us-east-1)

echo "Your application is available at: http://$ALB_DNS"
```

## ✅ Verification

1. **Check ECS Service Status**:
   ```bash
   aws ecs describe-services --cluster spring-demo-cluster --services spring-demo-service --region us-east-1
   ```

2. **Check Running Tasks**:
   ```bash
   aws ecs list-tasks --cluster spring-demo-cluster --service-name spring-demo-service --region us-east-1
   ```

3. **Test the Application**:
   ```bash
   curl http://YOUR_ALB_DNS/
   # Expected: "Welcome to AWS ECR-ECS Page"
   ```

## 🧹 Cleanup (Optional)

To avoid AWS charges, clean up resources when done:

```bash
# Delete ECS service
aws ecs update-service --cluster spring-demo-cluster --service spring-demo-service --desired-count 0 --region us-east-1
aws ecs delete-service --cluster spring-demo-cluster --service spring-demo-service --region us-east-1

# Delete cluster
aws ecs delete-cluster --cluster spring-demo-cluster --region us-east-1

# Delete ALB, target group, and security group
aws elbv2 delete-load-balancer --load-balancer-arn $ALB_ARN --region us-east-1
aws elbv2 delete-target-group --target-group-arn $TARGET_GROUP_ARN --region us-east-1
aws ec2 delete-security-group --group-id $SECURITY_GROUP_ID --region us-east-1

# Delete ECR repository
aws ecr delete-repository --repository-name ecr-ecs-spring-demo --force --region us-east-1
```

## 📊 Monitoring and Logs

- **ECS Console**: https://console.aws.amazon.com/ecs/
- **CloudWatch Logs**: https://console.aws.amazon.com/cloudwatch/
- **ECR Console**: https://console.aws.amazon.com/ecr/

## 🔧 Troubleshooting

1. **Service fails to start**: Check CloudWatch logs
2. **Health checks failing**: Verify security group rules and container port
3. **DNS resolution**: Wait 2-3 minutes for DNS propagation
4. **Permission errors**: Ensure IAM roles have correct policies

## 📝 Expected Output

Visiting your deployed URL should return:
```
Welcome to AWS ECR-ECS Page
```

This confirms your Spring Boot application is successfully running on AWS ECS! 🎉