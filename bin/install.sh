#!/bin/bash

set -e

ROOT_DIR="$(pwd)"
APP_DIR="$ROOT_DIR/app"
APP_PACKAGE="tastyigniter/tastyigniter:^v4.0"

function cleanup() {
    echo "🧹 Cleaning up..."
    rm -rf "$APP_DIR"
}
trap cleanup EXIT

# Check dependencies
for cmd in docker composer; do
    if ! command -v $cmd &>/dev/null; then
        echo "❌ $cmd is not installed. Please install it before running this script."
        exit 1
    fi
done

echo "📁 Creating fresh app directory at $APP_DIR..."
composer create-project "$APP_PACKAGE" "$APP_DIR" --prefer-dist --no-interaction --no-scripts

echo "✅ Fresh app directory created at $APP_DIR"
