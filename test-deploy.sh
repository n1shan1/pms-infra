#!/bin/bash
# Quick Test Script for Kustomize Deployment

set -e

echo "================================================"
echo "PMS Kustomize Deployment - Quick Test"
echo "================================================"
echo ""

# Change to pms-infra directory
cd "$(dirname "$0")"

echo "1. Building Kustomize (dry run)..."
kubectl kustomize overlays/local > /tmp/pms-kustomize-output.yaml
echo "   ✓ Kustomize build successful"
echo "   Output saved to: /tmp/pms-kustomize-output.yaml"
echo ""

echo "2. Counting resources..."
RESOURCE_COUNT=$(kubectl kustomize overlays/local | grep -c "^kind:")
echo "   ✓ Found $RESOURCE_COUNT resources"
echo ""

echo "3. Applying to cluster..."
kubectl apply -k overlays/local
echo ""

echo "4. Waiting 10 seconds for pods to initialize..."
sleep 10
echo ""

echo "5. Checking pod status..."
kubectl get pods -n pms
echo ""

echo "6. Checking services..."
kubectl get svc -n pms
echo ""

echo "7. Checking for pods with environment=local label..."
POD_COUNT=$(kubectl get pods -n pms -l environment=local --no-headers | wc -l)
echo "   ✓ Found $POD_COUNT pods with environment=local label"
echo ""

echo "8. Checking for CrashLoopBackOff..."
CRASH_COUNT=$(kubectl get pods -n pms --no-headers | grep -c "CrashLoopBackOff" || true)
if [ "$CRASH_COUNT" -eq 0 ]; then
    echo "   ✓ No pods in CrashLoopBackOff"
else
    echo "   ✗ WARNING: $CRASH_COUNT pods in CrashLoopBackOff"
    kubectl get pods -n pms | grep "CrashLoopBackOff"
fi
echo ""

echo "================================================"
echo "Deployment Summary"
echo "================================================"
echo "Resources deployed: $RESOURCE_COUNT"
echo "Pods found: $POD_COUNT"
echo "Namespace: pms"
echo "Environment: local"
echo ""
echo "Next steps:"
echo "  - Wait 60-90 seconds for all pods to reach Running"
echo "  - Run: kubectl get pods -n pms -w"
echo "  - Run: kubectl logs -n pms -l app=simulation"
echo "  - See KUSTOMIZE_TEST_RUN.md for detailed verification"
echo ""
echo "To cleanup:"
echo "  kubectl delete -k overlays/local"
echo "================================================"
