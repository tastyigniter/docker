#!/bin/bash

set -e

IMAGE_NAME="sampoyigi/tastyigniter-app:latest"

echo "🐳 Building Docker image: $IMAGE_NAME..."
docker build -t "$IMAGE_NAME" .

echo "✅ Docker image built and tagged as: $IMAGE_NAME"
