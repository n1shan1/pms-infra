# PMS Kubernetes Deployment Guide

## Quick Start (TL;DR)

```bash
# 1. Build images
cd pms-simulation && docker build -t pms-simulation:latest .
cd ../pms-trade-capture && docker build -t trade-capture:latest .
cd ../pms-validation && docker build -t validation-service:latest -f docker/Dockerfile .

# 2. Deploy everything
cd ../pms-infra
kubectl apply -f .

# 3. Watch pods start
kubectl get pods -n pms -w
```

**Expected result:** All pods reach "Running" status in 60-90 seconds.

---

## Detailed Step-by-Step Guide

### Step 1: Verify Prerequisites

```bash
# Check Kubernetes is running
kubectl cluster-info

# Check Docker is available
docker version

# Verify you're in the project root
ls -la
# Should see: pms-simulation/ pms-trade-capture/ pms-validation/ pms-infra/
```

---

### Step 2: Build Docker Images

**Why locally?** 
- Kubernetes manifests use `imagePullPolicy: Never`
- Images must exist in local Docker daemon
- Docker Desktop Kubernetes shares the Docker daemon

```bash
# Build simulation
cd pms-simulation
docker build -t pms-simulation:latest .
echo "✅ Simulation image built"

# Build trade-capture
cd ../pms-trade-capture
docker build -t trade-capture:latest .
echo "✅ Trade-capture image built"

# Build validation
cd ../pms-validation
docker build -t validation-service:latest -f docker/Dockerfile .
echo "✅ Validation image built"

# Verify images
cd ..
docker images | grep -E "pms-simulation|trade-capture|validation-service"
```

**Expected output:**
```
pms-simulation       latest   <image-id>   X seconds ago   XXX MB
trade-capture        latest   <image-id>   X seconds ago   XXX MB
validation-service   latest   <image-id>   X seconds ago   XXX MB
```

---

### Step 3: Deploy Infrastructure (Two Options)

#### Option A: Deploy All at Once (Recommended)
```bash
cd pms-infra
kubectl apply -f .
```

This applies all YAML files recursively, creating:
- Namespace
- All infrastructure services
- All application services

#### Option B: Deploy in Stages (For Debugging)
```bash
cd pms-infra

# Create namespace
kubectl apply -f namespace.yaml

# Deploy infrastructure
kubectl apply -f postgres/
kubectl apply -f rabbitmq/
kubectl apply -f kafka/
kubectl apply -f schema-registry/
kubectl apply -f redis/

# Wait for infrastructure to be ready (optional but recommended)
kubectl wait --for=condition=ready pod -l app=postgres -n pms --timeout=90s
kubectl wait --for=condition=ready pod -l app=rabbitmq -n pms --timeout=90s
kubectl wait --for=condition=ready pod -l app=kafka -n pms --timeout=120s
kubectl wait --for=condition=ready pod -l app=schema-registry -n pms --timeout=90s
kubectl wait --for=condition=ready pod -l app=redis -n pms --timeout=60s

# Deploy applications
kubectl apply -f simulation/
kubectl apply -f trade-capture/
kubectl apply -f validation/
```

---

### Step 4: Monitor Deployment

#### Watch Pod Status
```bash
kubectl get pods -n pms -w
```

**What to expect:**

1. **Init Containers Phase (10-30s)**
   ```
   simulation-xxx         0/1   Init:0/2      0     5s
   trade-capture-xxx      0/1   Init:0/4      0     5s
   validation-service-xxx 0/1   Init:0/4      0     5s
   ```
   - Pods waiting for dependencies
   - Init containers checking if services are reachable

2. **Container Creating Phase (5-10s)**
   ```
   simulation-xxx         0/1   PodInitializing   0     35s
   ```
   - Init containers passed
   - Main container starting

3. **Running Phase (20-40s)**
   ```
   simulation-xxx         0/1   Running   0     40s
   ```
   - Container started
   - Application initializing

4. **Ready Phase**
   ```
   simulation-xxx         1/1   Running   0     60s
   ```
   - Application fully started
   - Health checks passing (if configured)

---

#### Check Init Container Logs

If a pod is stuck in `Init:X/Y` status:

```bash
# List init containers
kubectl describe pod -n pms <pod-name> | grep "Init Containers:" -A 20

# View specific init container logs
kubectl logs -n pms <pod-name> -c wait-for-postgres
kubectl logs -n pms <pod-name> -c wait-for-rabbitmq
kubectl logs -n pms <pod-name> -c wait-for-kafka
```

**Normal output:**
```
waiting for postgres
waiting for postgres
<exits successfully>
```

**Problem output:**
```
waiting for postgres
waiting for postgres
waiting for postgres
<keeps waiting indefinitely>
```

**Solution:** Check if target service pod is running:
```bash
kubectl get pods -n pms -l app=postgres
```

---

#### Check Application Logs

```bash
# Simulation logs
kubectl logs -n pms -l app=simulation -f

# Trade-capture logs
kubectl logs -n pms -l app=trade-capture -f

# Validation logs
kubectl logs -n pms -l app=validation-service -f
```

**Good signs:**
- `Started <ApplicationName> in X seconds`
- `RabbitMQ stream Consumer: trade-stream`
- No errors about "Connection refused"
- No errors about "Unknown host"

**Bad signs:**
- `Connection refused`
- `UnknownHostException`
- `CrashLoopBackOff`
- Continuous restart messages

---

### Step 5: Verify Connectivity

#### Test Service DNS Resolution
```bash
# From any pod, test DNS
kubectl run -n pms test-pod --image=busybox:1.36 --rm -it --restart=Never -- sh

# Inside the pod:
nslookup postgres
nslookup rabbitmq
nslookup kafka
nslookup redis
exit
```

#### Test Port Connectivity
```bash
# Test from simulation pod
kubectl exec -n pms <simulation-pod-name> -- nc -zv postgres 5432
kubectl exec -n pms <simulation-pod-name> -- nc -zv rabbitmq 5552

# Test from trade-capture pod
kubectl exec -n pms <trade-capture-pod-name> -- nc -zv kafka 19092
kubectl exec -n pms <trade-capture-pod-name> -- nc -zv schema-registry 8081

# Test from validation pod
kubectl exec -n pms <validation-pod-name> -- nc -zv redis 6379
```

**Expected output:** `succeeded!` for all tests

---

### Step 6: Access Services (Optional)

#### RabbitMQ Management UI
```bash
kubectl port-forward -n pms svc/rabbitmq 15672:15672
```
Open browser: http://localhost:15672  
Login: guest / guest

#### Kafka UI (if control-center deployed)
```bash
kubectl port-forward -n pms svc/control-center 9021:9021
```
Open browser: http://localhost:9021

#### Application Endpoints
```bash
# Simulation
kubectl port-forward -n pms svc/simulation 4000:4000

# Trade Capture
kubectl port-forward -n pms svc/trade-capture 8082:8082

# Validation
kubectl port-forward -n pms svc/validation-service 8080:8080
```

---

## Troubleshooting

### Issue: Pods in CrashLoopBackOff

**Symptoms:**
```
simulation-xxx   0/1   CrashLoopBackOff   3   2m
```

**Diagnosis:**
```bash
# Check previous logs (from crashed container)
kubectl logs -n pms <pod-name> --previous

# Check events
kubectl describe pod -n pms <pod-name>
```

**Common causes:**

1. **Connection refused to dependency**
   - **Fix:** Verify init containers are present
   - **Verify:** `kubectl get pod -n pms <pod-name> -o yaml | grep initContainers`

2. **Wrong environment variable**
   - **Fix:** Check env vars: `kubectl get pod -n pms <pod-name> -o yaml | grep env -A 20`
   - **Compare:** With FIXES_APPLIED.md

3. **Image not found**
   - **Fix:** Rebuild image: `docker build -t <image-name>:latest .`
   - **Verify:** `docker images | grep <image-name>`

---

### Issue: Init Container Stuck

**Symptoms:**
```
simulation-xxx   0/1   Init:0/2   0   5m
```

**Diagnosis:**
```bash
kubectl logs -n pms <pod-name> -c wait-for-postgres
```

**Common causes:**

1. **Target service not running**
   ```bash
   kubectl get pods -n pms -l app=postgres
   ```
   **Fix:** Wait for infrastructure pods to start

2. **Service name mismatch**
   ```bash
   kubectl get svc -n pms
   ```
   **Fix:** Verify service name matches init container command

3. **Port not listening**
   ```bash
   kubectl exec -n pms <infrastructure-pod> -- netstat -tlnp
   ```
   **Fix:** Check service configuration

---

### Issue: Application Starts But Connection Fails Later

**Symptoms:**
- Pod shows "Running"
- Logs show connection errors after startup

**Example:**
```
org.postgresql.util.PSQLException: Connection refused
```

**Diagnosis:**
- Init containers only check if **port is open**
- They don't verify if **service is ready**

**Solution:**
Add readiness probes to infrastructure services:

```yaml
# Example for postgres
readinessProbe:
  exec:
    command:
    - pg_isready
    - -U
    - pms
  initialDelaySeconds: 5
  periodSeconds: 5
```

---

### Issue: Kafka Connection Timeout

**Symptoms:**
```
org.apache.kafka.common.errors.TimeoutException: 
  Failed to update metadata after 60000 ms
```

**Diagnosis:**
1. Check Kafka pod is running:
   ```bash
   kubectl get pods -n pms -l app=kafka
   ```

2. Check Kafka advertised listeners:
   ```bash
   kubectl exec -n pms <kafka-pod> -- env | grep ADVERTISED
   ```
   Should show: `KAFKA_ADVERTISED_LISTENERS=PLAINTEXT_INTERNAL://kafka:19092`

3. Verify application uses correct bootstrap servers:
   ```bash
   kubectl exec -n pms <app-pod> -- env | grep KAFKA_BOOTSTRAP
   ```
   Should show: `KAFKA_BOOTSTRAP_SERVERS=kafka:19092`

**Fix:** If advertised listeners include `localhost:9092`, apply the Kafka fix from FIXES_APPLIED.md

---

## Cleanup

### Delete Everything
```bash
kubectl delete namespace pms
```

This deletes:
- All pods
- All services
- All persistent volume claims
- The namespace itself

**⚠️ WARNING:** PersistentVolumeClaims will be deleted, **data will be lost**.

---

### Partial Cleanup

```bash
# Delete only applications (keep infrastructure)
kubectl delete -f pms-infra/simulation/
kubectl delete -f pms-infra/trade-capture/
kubectl delete -f pms-infra/validation/

# Delete only infrastructure (keep applications)
kubectl delete -f pms-infra/postgres/
kubectl delete -f pms-infra/rabbitmq/
kubectl delete -f pms-infra/kafka/
kubectl delete -f pms-infra/schema-registry/
kubectl delete -f pms-infra/redis/
```

---

## Success Checklist

- [ ] All Docker images built
- [ ] Namespace created
- [ ] All infrastructure pods running (1/1 Ready)
- [ ] All application pods running (1/1 Ready)
- [ ] No errors in application logs
- [ ] No CrashLoopBackOff
- [ ] Port forwarding works for at least one service
- [ ] DNS resolution works between pods

**Congratulations!** Your PMS system is running on Kubernetes.

---

## Next Steps

### Production Hardening (Not Included in Minimal Setup)

1. **Add Readiness Probes**
   - Postgres: `pg_isready`
   - RabbitMQ: `rabbitmq-diagnostics -q ping`
   - Kafka: `kafka-broker-api-versions`
   - Applications: `/actuator/health`

2. **Add Liveness Probes**
   - Detect and restart frozen containers

3. **Add Resource Limits**
   ```yaml
   resources:
     requests:
       memory: "512Mi"
       cpu: "250m"
     limits:
       memory: "1Gi"
       cpu: "500m"
   ```

4. **Add ConfigMaps/Secrets**
   - Externalize configuration
   - Secure credentials

5. **Add Persistent Volume Provisioning**
   - Use StorageClass for dynamic provisioning
   - Configure backup strategies

6. **Add Monitoring**
   - Prometheus metrics
   - Grafana dashboards
   - Log aggregation

7. **Add Ingress**
   - Expose services externally
   - Configure TLS/SSL

---

**For issues, see:**
- NETWORKING_AUDIT.md - Full networking analysis
- FIXES_APPLIED.md - Applied fixes and remaining issues
