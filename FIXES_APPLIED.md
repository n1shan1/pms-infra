# KUBERNETES NETWORKING FIXES APPLIED

## ✅ FIXES COMPLETED

### Fix #1: Simulation Service - Added Missing Environment Variables
**File:** `pms-infra/simulation/deployment.yaml`

**Added:**
```yaml
- name: DB_HOST
  value: "postgres"
- name: DB_NAME
  value: "pmsdb"
- name: KAFKA_BOOTSTRAP_SERVERS
  value: "kafka:19092"
- name: SPRING_KAFKA_BOOTSTRAP_SERVERS
  value: "kafka:19092"
- name: SCHEMA_REGISTRY_URL
  value: "http://schema-registry:8081"
- name: SPRING_KAFKA_PROPERTIES_SCHEMA_REGISTRY_URL
  value: "http://schema-registry:8081"
```

**Impact:** Simulation will now connect to Postgres and Kafka correctly instead of falling back to localhost.

---

### Fix #2: Kafka - Removed Unreachable Listener
**File:** `pms-infra/kafka/deployment.yaml`

**Changed:**
```yaml
# BEFORE:
KAFKA_ADVERTISED_LISTENERS: "PLAINTEXT://localhost:9092,PLAINTEXT_INTERNAL://kafka:19092"

# AFTER:
KAFKA_ADVERTISED_LISTENERS: "PLAINTEXT_INTERNAL://kafka:19092"
```

**Impact:** Eliminates confusion about localhost:9092 which is unreachable in Kubernetes.

---

### Fix #3: Init Containers for Startup Order
**Files:** 
- `pms-infra/simulation/deployment.yaml`
- `pms-infra/trade-capture/deployment.yaml`
- `pms-infra/validation/deployment.yaml`

**Added to simulation:**
```yaml
initContainers:
- name: wait-for-postgres
  image: busybox:1.36
  command: ['sh', '-c', 'until nc -z postgres 5432; do echo waiting for postgres; sleep 2; done']
- name: wait-for-rabbitmq
  image: busybox:1.36
  command: ['sh', '-c', 'until nc -z rabbitmq 5552; do echo waiting for rabbitmq stream; sleep 2; done']
```

**Added to trade-capture:**
```yaml
initContainers:
- name: wait-for-postgres
  image: busybox:1.36
  command: ['sh', '-c', 'until nc -z postgres 5432; do echo waiting for postgres; sleep 2; done']
- name: wait-for-rabbitmq
  image: busybox:1.36
  command: ['sh', '-c', 'until nc -z rabbitmq 5552; do echo waiting for rabbitmq stream; sleep 2; done']
- name: wait-for-kafka
  image: busybox:1.36
  command: ['sh', '-c', 'until nc -z kafka 19092; do echo waiting for kafka; sleep 2; done']
- name: wait-for-schema-registry
  image: busybox:1.36
  command: ['sh', '-c', 'until nc -z schema-registry 8081; do echo waiting for schema-registry; sleep 2; done']
```

**Added to validation:**
```yaml
initContainers:
- name: wait-for-postgres
  image: busybox:1.36
  command: ['sh', '-c', 'until nc -z postgres 5432; do echo waiting for postgres; sleep 2; done']
- name: wait-for-redis
  image: busybox:1.36
  command: ['sh', '-c', 'until nc -z redis 6379; do echo waiting for redis; sleep 2; done']
- name: wait-for-kafka
  image: busybox:1.36
  command: ['sh', '-c', 'until nc -z kafka 19092; do echo waiting for kafka; sleep 2; done']
- name: wait-for-schema-registry
  image: busybox:1.36
  command: ['sh', '-c', 'until nc -z schema-registry 8081; do echo waiting for schema-registry; sleep 2; done']
```

**Impact:** 
- Pods will not start until their dependencies are network-accessible
- Prevents "Connection Refused" errors during Spring context initialization
- Eliminates CrashLoopBackOff on first deployment

---

## ⚠️ REMAINING ISSUES (Require Application Code Changes)

### Issue #1: Simulation Application Hardcoded PostgreSQL URL
**File:** `pms-simulation/src/main/resources/application.yaml`

**Current (WRONG):**
```yaml
datasource:
  url: jdbc:postgresql://localhost:5432/pmsdb
```

**Required Fix:**
```yaml
datasource:
  url: jdbc:postgresql://${DB_HOST:localhost}:5432/${DB_NAME:pmsdb}
```

**Action Required:**
1. Update `pms-simulation/src/main/resources/application.yaml`
2. Rebuild Docker image: `docker build -t pms-simulation:latest pms-simulation/`
3. Redeploy to Kubernetes

**Workaround Applied:**
- Added `SPRING_DATASOURCE_URL` env var to override the hardcoded value
- This works but is fragile (relies on Spring Boot property override precedence)

---

### Issue #2: Simulation RabbitMQ Host Resolution
**File:** `pms-simulation/src/main/java/com/dtcc/simulation/service/RabbitStreamProducer.java`

**Current (FRAGILE):**
```java
String host = System.getenv("RABBITMQ_HOST");
if (host == null || host.isBlank()) {
    host = "localhost";
}
```

**Why It's Fragile:**
- Uses `System.getenv()` instead of Spring's `@Value`
- Falls back to localhost if env var not set
- No integration with Spring's property system

**Recommended Fix:**
```java
@Value("${app.rabbitmq.stream.host:localhost}")
private String host;

@PostConstruct
public void init() {
    env = createEnvironmentWithRetry(host);
    // ... rest of code
}
```

**Current Status:**
- ✅ Works because we set `RABBITMQ_HOST` env var in K8s deployment
- ⚠️ But inconsistent with rest of codebase (uses @Value elsewhere)

---

## 📋 TESTING CHECKLIST

Before deploying, verify:

### 1. Build All Docker Images
```bash
cd pms-simulation
docker build -t pms-simulation:latest .

cd ../pms-trade-capture
docker build -t trade-capture:latest .

cd ../pms-validation
docker build -t validation-service:latest -f docker/Dockerfile .
```

### 2. Deploy Infrastructure First
```bash
kubectl apply -f pms-infra/namespace.yaml
kubectl apply -f pms-infra/postgres/
kubectl apply -f pms-infra/rabbitmq/
kubectl apply -f pms-infra/kafka/
kubectl apply -f pms-infra/schema-registry/
kubectl apply -f pms-infra/redis/
```

### 3. Wait for Infrastructure Ready
```bash
kubectl wait --for=condition=ready pod -l app=postgres -n pms --timeout=60s
kubectl wait --for=condition=ready pod -l app=rabbitmq -n pms --timeout=60s
kubectl wait --for=condition=ready pod -l app=kafka -n pms --timeout=60s
kubectl wait --for=condition=ready pod -l app=schema-registry -n pms --timeout=60s
kubectl wait --for=condition=ready pod -l app=redis -n pms --timeout=60s
```

### 4. Deploy Applications
```bash
kubectl apply -f pms-infra/simulation/
kubectl apply -f pms-infra/trade-capture/
kubectl apply -f pms-infra/validation/
```

### 5. Monitor Pod Startup
```bash
# Watch all pods
kubectl get pods -n pms -w

# Check init container logs
kubectl logs -n pms <pod-name> -c wait-for-postgres
kubectl logs -n pms <pod-name> -c wait-for-rabbitmq

# Check application logs
kubectl logs -n pms -l app=simulation -f
kubectl logs -n pms -l app=trade-capture -f
kubectl logs -n pms -l app=validation-service -f
```

### 6. Verify Connectivity
```bash
# Test RabbitMQ Stream
kubectl exec -n pms -it <simulation-pod> -- nc -zv rabbitmq 5552

# Test PostgreSQL
kubectl exec -n pms -it <trade-capture-pod> -- nc -zv postgres 5432

# Test Kafka
kubectl exec -n pms -it <validation-pod> -- nc -zv kafka 19092

# Test Redis
kubectl exec -n pms -it <validation-pod> -- nc -zv redis 6379
```

---

## 🔍 TROUBLESHOOTING GUIDE

### Symptom: Init Container Stuck in "Running"
**Cause:** Target service not starting or DNS not resolving

**Debug:**
```bash
kubectl logs -n pms <pod-name> -c <init-container-name>
kubectl describe pod -n pms <pod-name>
```

**Fix:**
- Check target service pod is running: `kubectl get pods -n pms`
- Check service exists: `kubectl get svc -n pms`
- Check DNS: `kubectl exec -n pms <pod-name> -c <init-container-name> -- nslookup postgres`

---

### Symptom: Application Pod CrashLoopBackOff After Init Containers Pass
**Cause:** Service port open but protocol not ready (e.g., PostgreSQL initializing)

**Debug:**
```bash
kubectl logs -n pms <pod-name> --previous
```

**Fix:**
- Add readiness probes to infrastructure services
- Increase init container wait time
- Add retry logic in application code

---

### Symptom: "Connection Refused" Errors in Logs
**Possible Causes:**
1. Init containers not added → **Solution:** Redeploy with init containers
2. Service name mismatch → **Solution:** Check service name matches DNS hostname
3. Wrong port → **Solution:** Verify port in service matches application config
4. Service not ready → **Solution:** Add readiness probe

---

### Symptom: Simulation Can't Connect to Kafka
**Cause:** Missing KAFKA_BOOTSTRAP_SERVERS env var (now fixed)

**Verify Fix:**
```bash
kubectl exec -n pms <simulation-pod> -- env | grep KAFKA
# Should show: KAFKA_BOOTSTRAP_SERVERS=kafka:19092
```

---

## 📊 EXPECTED STARTUP SEQUENCE

```
1. Infrastructure pods start in parallel
   ├── postgres (10-15s)
   ├── rabbitmq (15-20s - plugin loading)
   ├── kafka (20-30s - controller election)
   ├── schema-registry (waits for kafka)
   └── redis (5-10s)

2. Application init containers wait for dependencies
   ├── simulation waits for: postgres, rabbitmq
   ├── trade-capture waits for: postgres, rabbitmq, kafka, schema-registry
   └── validation waits for: postgres, redis, kafka, schema-registry

3. Applications start
   ├── simulation (Spring Boot startup ~20s)
   ├── trade-capture (Spring Boot + Liquibase ~30s)
   └── validation (Spring Boot startup ~20s)

Total expected time: 60-90 seconds for full deployment
```

---

## 🎯 SUCCESS CRITERIA

All pods should reach "Running" status:
```bash
kubectl get pods -n pms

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

**No CrashLoopBackOff, No Errors in logs related to:**
- Connection refused
- Unknown host
- DNS resolution failures
- RabbitMQ Stream connection failures
- PostgreSQL connection failures

---

**END OF FIXES SUMMARY**
