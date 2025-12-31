# KUSTOMIZE TEST RUN - PMS Infrastructure

## Structure Created

```
pms-infra/
├── base/
│   ├── kustomization.yaml
│   ├── namespace.yaml
│   ├── postgres/
│   │   ├── deployment.yaml
│   │   └── service.yaml
│   ├── rabbitmq/
│   │   ├── deployment.yaml
│   │   └── service.yaml
│   ├── kafka/
│   │   ├── deployment.yaml
│   │   └── service.yaml
│   ├── schema-registry/
│   │   ├── deployment.yaml
│   │   └── service.yaml
│   ├── redis/
│   │   ├── deployment.yaml
│   │   └── service.yaml
│   ├── simulation/
│   │   ├── deployment.yaml
│   │   └── service.yaml
│   ├── trade-capture/
│   │   ├── deployment.yaml
│   │   └── service.yaml
│   └── validation/
│       ├── deployment.yaml
│       └── service.yaml
└── overlays/
    └── local/
        └── kustomization.yaml
```

---

## Test Run Commands

### 1. Build Kustomize (Dry Run)
```bash
cd /mnt/c/Developer/pms-new/pms-infra
kubectl kustomize overlays/local
```

**Expected:** YAML output with all resources, no errors

---

### 2. Apply Kustomize
```bash
kubectl apply -k overlays/local
```

**Expected output:**
```
namespace/pms created
service/postgres created
persistentvolumeclaim/postgres-pvc created
deployment.apps/postgres created
service/rabbitmq created
persistentvolumeclaim/rabbitmq-pvc created
deployment.apps/rabbitmq created
service/kafka created
persistentvolumeclaim/kafka-pvc created
deployment.apps/kafka created
service/schema-registry created
deployment.apps/schema-registry created
service/redis created
persistentvolumeclaim/redis-pvc created
deployment.apps/redis created
service/simulation created
deployment.apps/simulation created
service/trade-capture created
deployment.apps/trade-capture created
service/validation-service created
deployment.apps/validation-service created
```

---

### 3. Verify Pods
```bash
kubectl get pods -n pms
```

**Expected:** All pods reach `1/1 Running` within 60-90 seconds

```
NAME                                  READY   STATUS    RESTARTS   AGE
postgres-xxx                          1/1     Running   0          2m
rabbitmq-xxx                          1/1     Running   0          2m
kafka-xxx                             1/1     Running   0          2m
schema-registry-xxx                   1/1     Running   0          2m
redis-xxx                             1/1     Running   0          2m
simulation-xxx                        1/1     Running   0          1m
trade-capture-xxx                     1/1     Running   0          1m
validation-service-xxx                1/1     Running   0          1m
```

**No CrashLoopBackOff allowed**

---

### 4. Verify Services
```bash
kubectl get svc -n pms
```

**Expected output:**
```
NAME                 TYPE        CLUSTER-IP      EXTERNAL-IP   PORT(S)                      AGE
postgres             ClusterIP   10.x.x.x        <none>        5432/TCP                     2m
rabbitmq             ClusterIP   10.x.x.x        <none>        5672/TCP,15672/TCP,5552/TCP  2m
kafka                ClusterIP   10.x.x.x        <none>        9092/TCP,19092/TCP,9093/TCP  2m
schema-registry      ClusterIP   10.x.x.x        <none>        8081/TCP                     2m
redis                ClusterIP   10.x.x.x        <none>        6379/TCP                     2m
simulation           ClusterIP   10.x.x.x        <none>        4000/TCP                     1m
trade-capture        ClusterIP   10.x.x.x        <none>        8082/TCP                     1m
validation-service   ClusterIP   10.x.x.x        <none>        8080/TCP                     1m
```

**All services have ClusterIP assigned**

---

### 5. Verify Labels Added by Kustomize
```bash
kubectl get pods -n pms --show-labels
```

**Expected:** All pods should have these labels:
- `environment=local`
- `managed-by=kustomize`

```bash
kubectl get pods -n pms -l environment=local
```

**Expected:** All 8 pods listed

---

## Network Verification

### 6. Test DNS Resolution from Simulation Pod

```bash
# Get simulation pod name
SIMULATION_POD=$(kubectl get pod -n pms -l app=simulation -o jsonpath='{.items[0].metadata.name}')

# Test DNS
kubectl exec -n pms $SIMULATION_POD -- nslookup postgres
kubectl exec -n pms $SIMULATION_POD -- nslookup rabbitmq
kubectl exec -n pms $SIMULATION_POD -- nslookup kafka
```

**Expected:** All DNS lookups succeed with valid IPs

---

### 7. Test Port Connectivity from Simulation Pod

```bash
# Test PostgreSQL
kubectl exec -n pms $SIMULATION_POD -- nc -zv postgres 5432

# Test RabbitMQ Stream
kubectl exec -n pms $SIMULATION_POD -- nc -zv rabbitmq 5552

# Test Kafka
kubectl exec -n pms $SIMULATION_POD -- nc -zv kafka 19092
```

**Expected:** All connections succeed

---

### 8. Test DNS Resolution from Trade-Capture Pod

```bash
# Get trade-capture pod name
TRADE_POD=$(kubectl get pod -n pms -l app=trade-capture -o jsonpath='{.items[0].metadata.name}')

# Test DNS
kubectl exec -n pms $TRADE_POD -- nslookup postgres
kubectl exec -n pms $TRADE_POD -- nslookup rabbitmq
kubectl exec -n pms $TRADE_POD -- nslookup kafka
kubectl exec -n pms $TRADE_POD -- nslookup schema-registry
```

**Expected:** All DNS lookups succeed

---

### 9. Test Port Connectivity from Trade-Capture Pod

```bash
# Test PostgreSQL
kubectl exec -n pms $TRADE_POD -- nc -zv postgres 5432

# Test RabbitMQ Stream
kubectl exec -n pms $TRADE_POD -- nc -zv rabbitmq 5552

# Test Kafka
kubectl exec -n pms $TRADE_POD -- nc -zv kafka 19092

# Test Schema Registry
kubectl exec -n pms $TRADE_POD -- nc -zv schema-registry 8081
```

**Expected:** All connections succeed

---

### 10. Test DNS Resolution from Validation Pod

```bash
# Get validation pod name
VALIDATION_POD=$(kubectl get pod -n pms -l app=validation-service -o jsonpath='{.items[0].metadata.name}')

# Test DNS
kubectl exec -n pms $VALIDATION_POD -- nslookup postgres
kubectl exec -n pms $VALIDATION_POD -- nslookup redis
kubectl exec -n pms $VALIDATION_POD -- nslookup kafka
kubectl exec -n pms $VALIDATION_POD -- nslookup schema-registry
```

**Expected:** All DNS lookups succeed

---

### 11. Test Port Connectivity from Validation Pod

```bash
# Test PostgreSQL
kubectl exec -n pms $VALIDATION_POD -- nc -zv postgres 5432

# Test Redis
kubectl exec -n pms $VALIDATION_POD -- nc -zv redis 6379

# Test Kafka
kubectl exec -n pms $VALIDATION_POD -- nc -zv kafka 19092

# Test Schema Registry
kubectl exec -n pms $VALIDATION_POD -- nc -zv schema-registry 8081
```

**Expected:** All connections succeed

---

### 12. Check Application Logs for Connection Errors

```bash
# Check simulation logs
kubectl logs -n pms -l app=simulation --tail=50 | grep -i "connection refused"

# Check trade-capture logs
kubectl logs -n pms -l app=trade-capture --tail=50 | grep -i "connection refused"

# Check validation logs
kubectl logs -n pms -l app=validation-service --tail=50 | grep -i "connection refused"
```

**Expected:** No output (no connection refused errors)

---

### 13. Verify Init Containers Completed

```bash
kubectl get pods -n pms -o json | jq -r '.items[] | select(.status.initContainerStatuses != null) | .metadata.name + ": " + (.status.initContainerStatuses | map(.name + "=" + (.state.terminated.reason // "running")) | join(", "))'
```

**Expected:** All init containers show `Completed`

---

## Success Criteria Checklist

- [ ] `kubectl kustomize overlays/local` builds without errors
- [ ] `kubectl apply -k overlays/local` succeeds
- [ ] All 8 pods reach `1/1 Running` status
- [ ] No pods in CrashLoopBackOff
- [ ] All services have ClusterIP assigned
- [ ] Labels `environment=local` and `managed-by=kustomize` present on all resources
- [ ] DNS resolution works: postgres, rabbitmq, kafka, redis, schema-registry
- [ ] Port connectivity works from simulation pod
- [ ] Port connectivity works from trade-capture pod
- [ ] Port connectivity works from validation pod
- [ ] No "connection refused" errors in application logs
- [ ] Init containers all show `Completed` status

---

## Common Failure Modes & Fixes

### Failure: `kubectl kustomize` returns error

**Error:**
```
Error: accumulating resources: accumulation err='accumulating resources from '../../base': 
'/mnt/c/Developer/pms-new/pms-infra/base' must resolve to a file'
```

**Cause:** Incorrect path in `bases:` field

**Fix:**
```yaml
# overlays/local/kustomization.yaml
bases:
  - ../../base  # Must point to directory containing kustomization.yaml
```

---

### Failure: `error: resource mapping not found`

**Error:**
```
error: resource mapping not found for name: "postgres" namespace: "pms" 
from "STDIN": no matches for kind "Deployment" in version "apps/v1"
```

**Cause:** Kubernetes API version mismatch or resources not listed in kustomization.yaml

**Fix:** Verify all resources listed in `base/kustomization.yaml`

---

### Failure: Pods stuck in `Init:0/2`

**Symptoms:**
```
simulation-xxx   0/1   Init:0/2   0   5m
```

**Cause:** Init containers waiting for dependencies that aren't ready

**Debug:**
```bash
kubectl logs -n pms simulation-xxx -c wait-for-postgres
kubectl logs -n pms simulation-xxx -c wait-for-rabbitmq
```

**Fix:** Check if infrastructure pods are running:
```bash
kubectl get pods -n pms -l app=postgres
kubectl get pods -n pms -l app=rabbitmq
```

---

### Failure: DNS Resolution Fails

**Symptoms:**
```bash
kubectl exec -n pms $SIMULATION_POD -- nslookup postgres
# Returns: server can't find postgres: NXDOMAIN
```

**Cause:** Service not created or wrong namespace

**Debug:**
```bash
kubectl get svc -n pms postgres
```

**Fix:** Ensure service exists and pod is in same namespace

---

### Failure: Port Connection Refused

**Symptoms:**
```bash
kubectl exec -n pms $SIMULATION_POD -- nc -zv postgres 5432
# Returns: Connection refused
```

**Cause:** Service port not listening yet

**Debug:**
```bash
kubectl logs -n pms -l app=postgres --tail=20
```

**Fix:** Wait for service to fully initialize or check if service is crashlooping

---

### Failure: CrashLoopBackOff

**Symptoms:**
```
simulation-xxx   0/1   CrashLoopBackOff   3   2m
```

**Debug:**
```bash
kubectl logs -n pms simulation-xxx --previous
kubectl describe pod -n pms simulation-xxx
```

**Common causes:**
1. Missing environment variables
2. Init containers passed but service not ready
3. Application configuration error

**Fix:** Check FIXES_APPLIED.md for known issues and workarounds

---

## Cleanup

```bash
# Delete all resources
kubectl delete -k overlays/local

# Verify deletion
kubectl get all -n pms
kubectl get pvc -n pms
kubectl get namespace pms
```

**Expected:** All resources deleted

---

## Re-deploy

```bash
# Re-apply
kubectl apply -k overlays/local

# Watch pods
kubectl get pods -n pms -w
```

---

## Kustomize Benefits Demonstrated

1. **File Organization:** Base manifests unchanged, overlay adds labels
2. **Environment Switch:** Can add `overlays/dev`, `overlays/prod` later
3. **Label Management:** Common labels applied automatically
4. **Single Command Deploy:** `kubectl apply -k overlays/local`
5. **Dry Run Testing:** `kubectl kustomize overlays/local` before apply

---

## What Kustomize Changed

### Added Labels to All Resources:
```yaml
metadata:
  labels:
    environment: local
    managed-by: kustomize
```

### Applied to:
- Deployments
- Services
- PersistentVolumeClaims
- Pods (via deployment template)
- Namespace

**Everything else:** Unchanged from base

---

## Next Steps (Future)

1. Add `overlays/dev` with different replica counts
2. Add `overlays/prod` with resource limits
3. Use `configMapGenerator` for environment-specific configs
4. Add namespace suffix per environment
5. Use patches for environment-specific changes

**For now:** Keep it simple. Kustomize is just a file organizer.
