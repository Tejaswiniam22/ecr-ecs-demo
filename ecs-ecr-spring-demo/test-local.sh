#!/bin/bash

# Local Testing Script
# Tests the Spring Boot application locally before deployment

echo "🧪 Testing Spring Boot Application Locally"
echo "=========================================="

# Step 1: Build the application
echo "🔨 Building application..."
mvn clean package -DskipTests
if [ $? -ne 0 ]; then
    echo "❌ Build failed"
    exit 1
fi

# Step 2: Test with Java directly
echo "☕ Testing with Java..."
echo "Starting application (will run for 10 seconds)..."

# Start the application in background
java -jar target/ecr-ecs-spring-demo-1.0.0.jar &
JAVA_PID=$!

# Wait for application to start
sleep 5

# Test the endpoint
echo "🌐 Testing endpoint..."
RESPONSE=$(curl -s http://localhost:8080/ || echo "FAILED")

if [ "$RESPONSE" = "Welcome to AWS ECR-ECS Page" ]; then
    echo "✅ Java test: SUCCESS"
    echo "✅ Response: $RESPONSE"
else
    echo "❌ Java test: FAILED"
    echo "❌ Response: $RESPONSE"
fi

# Stop the Java application
kill $JAVA_PID 2>/dev/null
wait $JAVA_PID 2>/dev/null

sleep 2

# Step 3: Test with Docker
echo ""
echo "🐳 Testing with Docker..."
echo "Building Docker image..."

docker build -t ecr-ecs-spring-demo:test . >/dev/null 2>&1
if [ $? -ne 0 ]; then
    echo "❌ Docker build failed"
    exit 1
fi

echo "Starting Docker container..."
docker run -d -p 8080:8080 --name spring-test ecr-ecs-spring-demo:test >/dev/null

# Wait for container to start
sleep 5

# Test the endpoint
echo "🌐 Testing Docker endpoint..."
DOCKER_RESPONSE=$(curl -s http://localhost:8080/ || echo "FAILED")

if [ "$DOCKER_RESPONSE" = "Welcome to AWS ECR-ECS Page" ]; then
    echo "✅ Docker test: SUCCESS"
    echo "✅ Response: $DOCKER_RESPONSE"
else
    echo "❌ Docker test: FAILED"
    echo "❌ Response: $DOCKER_RESPONSE"
fi

# Cleanup
docker stop spring-test >/dev/null 2>&1
docker rm spring-test >/dev/null 2>&1
docker rmi ecr-ecs-spring-demo:test >/dev/null 2>&1

echo ""
if [ "$RESPONSE" = "Welcome to AWS ECR-ECS Page" ] && [ "$DOCKER_RESPONSE" = "Welcome to AWS ECR-ECS Page" ]; then
    echo "🎉 ALL TESTS PASSED! Ready for AWS deployment."
    echo ""
    echo "🚀 Next steps:"
    echo "1. Deploy to ECR: ./deploy-ecr.sh"
    echo "2. Deploy to ECS: ./deploy-to-ecs.sh"
else
    echo "❌ Some tests failed. Please check the application."
fi