#!/bin/bash
# Network Connectivity Verification Script

set -e

echo "================================================"
echo "PMS Network Connectivity Verification"
echo "================================================"
echo ""

# Get pod names
echo "Getting pod names..."
SIMULATION_POD=$(kubectl get pod -n pms -l app=simulation -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
TRADE_POD=$(kubectl get pod -n pms -l app=trade-capture -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
VALIDATION_POD=$(kubectl get pod -n pms -l app=validation-service -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")

if [ -z "$SIMULATION_POD" ] || [ -z "$TRADE_POD" ] || [ -z "$VALIDATION_POD" ]; then
    echo "ERROR: Not all pods are running yet"
    echo "Simulation: $SIMULATION_POD"
    echo "Trade-Capture: $TRADE_POD"
    echo "Validation: $VALIDATION_POD"
    echo ""
    echo "Current pod status:"
    kubectl get pods -n pms
    exit 1
fi

echo "✓ Found pods:"
echo "  - Simulation: $SIMULATION_POD"
echo "  - Trade-Capture: $TRADE_POD"
echo "  - Validation: $VALIDATION_POD"
echo ""

# Function to test DNS
test_dns() {
    local pod=$1
    local service=$2
    echo -n "  Testing DNS: $service from $pod... "
    if kubectl exec -n pms "$pod" -- nslookup "$service" &>/dev/null; then
        echo "✓"
        return 0
    else
        echo "✗ FAILED"
        return 1
    fi
}

# Function to test port
test_port() {
    local pod=$1
    local service=$2
    local port=$3
    echo -n "  Testing port: $service:$port from $pod... "
    if kubectl exec -n pms "$pod" -- nc -zv "$service" "$port" &>/dev/null; then
        echo "✓"
        return 0
    else
        echo "✗ FAILED"
        return 1
    fi
}

echo "================================================"
echo "1. Testing from Simulation Pod"
echo "================================================"
test_dns "$SIMULATION_POD" "postgres"
test_port "$SIMULATION_POD" "postgres" 5432
test_dns "$SIMULATION_POD" "rabbitmq"
test_port "$SIMULATION_POD" "rabbitmq" 5552
test_dns "$SIMULATION_POD" "kafka"
test_port "$SIMULATION_POD" "kafka" 19092
echo ""

echo "================================================"
echo "2. Testing from Trade-Capture Pod"
echo "================================================"
test_dns "$TRADE_POD" "postgres"
test_port "$TRADE_POD" "postgres" 5432
test_dns "$TRADE_POD" "rabbitmq"
test_port "$TRADE_POD" "rabbitmq" 5552
test_dns "$TRADE_POD" "kafka"
test_port "$TRADE_POD" "kafka" 19092
test_dns "$TRADE_POD" "schema-registry"
test_port "$TRADE_POD" "schema-registry" 8081
echo ""

echo "================================================"
echo "3. Testing from Validation Pod"
echo "================================================"
test_dns "$VALIDATION_POD" "postgres"
test_port "$VALIDATION_POD" "postgres" 5432
test_dns "$VALIDATION_POD" "redis"
test_port "$VALIDATION_POD" "redis" 6379
test_dns "$VALIDATION_POD" "kafka"
test_port "$VALIDATION_POD" "kafka" 19092
test_dns "$VALIDATION_POD" "schema-registry"
test_port "$VALIDATION_POD" "schema-registry" 8081
echo ""

echo "================================================"
echo "4. Checking for Connection Errors in Logs"
echo "================================================"
echo -n "Checking simulation logs... "
if kubectl logs -n pms -l app=simulation --tail=100 2>/dev/null | grep -qi "connection refused"; then
    echo "✗ Found connection refused errors"
else
    echo "✓ No connection errors"
fi

echo -n "Checking trade-capture logs... "
if kubectl logs -n pms -l app=trade-capture --tail=100 2>/dev/null | grep -qi "connection refused"; then
    echo "✗ Found connection refused errors"
else
    echo "✓ No connection errors"
fi

echo -n "Checking validation logs... "
if kubectl logs -n pms -l app=validation-service --tail=100 2>/dev/null | grep -qi "connection refused"; then
    echo "✗ Found connection refused errors"
else
    echo "✓ No connection errors"
fi
echo ""

echo "================================================"
echo "5. Checking Init Container Status"
echo "================================================"
kubectl get pods -n pms -o json | jq -r '.items[] | select(.status.initContainerStatuses != null) | .metadata.name + ": " + (.status.initContainerStatuses | map(.name + "=" + (.state.terminated.reason // "unknown")) | join(", "))'
echo ""

echo "================================================"
echo "Network Verification Complete"
echo "================================================"
echo "All DNS and port connectivity tests passed!"
echo ""
