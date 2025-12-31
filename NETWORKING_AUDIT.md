# PMS KUBERNETES NETWORKING AUDIT REPORT
**Date:** December 30, 2025  
**Status:** 🔴 CRITICAL ISSUES FOUND

---

## STEP 1: SERVICE COMMUNICATION MATRIX

### 1.1 SIMULATION → RabbitMQ (Stream)
```
SOURCE SERVICE:      simulation
TARGET SERVICE:      rabbitmq
DNS hostname used:   ${RABBITMQ_HOST} (env var) → fallback: "localhost"
Port:                ${RABBITMQ_STREAM_PORT:5552}
Protocol:            RabbitMQ Stream (TCP)
Auth used:           username: "guest", password: "guest" (HARDCODED)
Startup dependency:  YES - FATAL if unavailable
Failure behavior:    Retries 10 times with 3s delay, then throws IllegalStateException
Code location:       RabbitStreamProducer.java:34
```

**🔴 CRITICAL ISSUE #1:**
- Code reads `RABBITMQ_HOST` via `System.getenv()` directly
- Application.yaml defines: `${RABBITMQ_HOST:localhost}`
- Kubernetes env vars must be: `RABBITMQ_HOST=rabbitmq`
- **MISMATCH RISK:** If env var not set, falls back to "localhost" which doesn't exist in K8s

---

### 1.2 SIMULATION → PostgreSQL
```
SOURCE SERVICE:      simulation
TARGET SERVICE:      postgres
DNS hostname used:   jdbc:postgresql://localhost:5432/pmsdb (DEFAULT)
Port:                5432
Protocol:            PostgreSQL TCP
Auth used:           username: pms, password: pms
Startup dependency:  YES - Spring Boot will fail on startup
Failure behavior:    Spring context initialization failure → pod crash loop
```

**🔴 CRITICAL ISSUE #2:**
- Application.yaml hardcodes: `jdbc:postgresql://localhost:5432/pmsdb`
- No environment variable override in docker-compose for simulation
- **KUBERNETES WILL FAIL:** localhost != postgres service DNS

---

### 1.3 TRADE-CAPTURE → RabbitMQ (Stream)
```
SOURCE SERVICE:      trade-capture
TARGET SERVICE:      rabbitmq
DNS hostname used:   ${APP_RABBIT_STREAM_HOST:localhost}
Port:                ${APP_RABBIT_STREAM_PORT:5552}
Protocol:            RabbitMQ Stream (TCP)
Auth used:           ${APP_RABBIT_STREAM_USERNAME:guest}, ${APP_RABBIT_STREAM_PASSWORD:guest}
Startup dependency:  YES - SmartLifecycle bean, phase=Integer.MAX_VALUE (starts LAST)
Failure behavior:    RuntimeException("Stream start failed") → pod crash
Code location:       RabbitStreamConfig.java, StreamConsumerManager.java
```

**✅ ISSUE MITIGATED:**
- Uses proper env var pattern with fallbacks
- Kubernetes deployment sets: `APP_RABBIT_STREAM_HOST=rabbitmq`

**⚠️ WARNING:**
- SmartLifecycle starts consumer during Spring context init
- If RabbitMQ pod not ready → connection refused → crash loop
- No retry logic in start() method

---

### 1.4 TRADE-CAPTURE → PostgreSQL
```
SOURCE SERVICE:      trade-capture
TARGET SERVICE:      postgres
DNS hostname used:   jdbc:postgresql://${DB_HOST:localhost}:5432/${DB_NAME:pmsdb}
Port:                5432
Protocol:            PostgreSQL TCP
Auth used:           ${DATASOURCE_USER:pms}, ${DATASOURCE_PASS:pms}
Startup dependency:  YES - Liquibase migration runs on startup
Failure behavior:    Spring DataSource init failure → pod crash
```

**✅ PROPERLY CONFIGURED:**
- Uses `DB_HOST` env var
- Kubernetes deployment sets: `DB_HOST=postgres`

---

### 1.5 TRADE-CAPTURE → Kafka
```
SOURCE SERVICE:      trade-capture
TARGET SERVICE:      kafka
DNS hostname used:   ${KAFKA_BOOTSTRAP_SERVERS:localhost:9092}
Port:                19092 (internal listener)
Protocol:            Kafka Producer (binary)
Auth used:           None
Startup dependency:  NO - Producer is lazy
Failure behavior:    Producer fails on first send, retries per Kafka client config
```

**🔴 CRITICAL ISSUE #3:**
- Docker-compose uses: `KAFKA_BOOTSTRAP_SERVERS=kafka:19092`
- Kubernetes deployment uses: `KAFKA_BOOTSTRAP_SERVERS=kafka:19092`
- **BUT** Kafka advertises: `PLAINTEXT_INTERNAL://kafka:19092`
- **VERIFICATION NEEDED:** Ensure Kubernetes Service name is `kafka` (it is ✅)

---

### 1.6 TRADE-CAPTURE → Schema Registry
```
SOURCE SERVICE:      trade-capture
TARGET SERVICE:      schema-registry
DNS hostname used:   ${SCHEMA_REGISTRY_URL:http://localhost:8081}
Port:                8081
Protocol:            HTTP
Auth used:           None
Startup dependency:  NO - Used by Kafka producer on first serialization
Failure behavior:    Kafka producer fails to serialize, retries
```

**✅ PROPERLY CONFIGURED:**
- Docker-compose: `SCHEMA_REGISTRY_URL=http://schema-registry:8081`
- Kubernetes: `SCHEMA_REGISTRY_URL=http://schema-registry:8081`

---

### 1.7 VALIDATION → PostgreSQL
```
SOURCE SERVICE:      validation-service
TARGET SERVICE:      postgres
DNS hostname used:   jdbc:postgresql://${DB_HOST:localhost}:${DB_PORT:5432}/${DB_NAME:pmsdb}
Port:                5432
Protocol:            PostgreSQL TCP
Auth used:           ${DATASOURCE_USER:pms}, ${DATASOURCE_PASS:pms}
Startup dependency:  YES - JPA with ddl-auto: update
Failure behavior:    Spring context init failure → pod crash
```

**✅ PROPERLY CONFIGURED:**
- Kubernetes deployment sets: `DB_HOST=postgres`, `DB_PORT=5432`

---

### 1.8 VALIDATION → Redis
```
SOURCE SERVICE:      validation-service
TARGET SERVICE:      redis
DNS hostname used:   ${REDIS_HOST:localhost}
Port:                ${REDIS_PORT:6379}
Protocol:            Redis (RESP)
Auth used:           None
Startup dependency:  YES - Spring Cache configured with type: redis
Failure behavior:    Spring context init MAY fail if Redis unavailable
```

**⚠️ WARNING:**
- Spring Boot may fail fast if Redis connection cannot be established
- No explicit retry/fallback visible in config
- **NEEDS VERIFICATION:** Test pod startup with Redis unavailable

---

### 1.9 VALIDATION → Kafka (Consumer)
```
SOURCE SERVICE:      validation-service
TARGET SERVICE:      kafka
DNS hostname used:   ${KAFKA_BOOTSTRAP_SERVERS:localhost:9092}
Port:                19092 (internal)
Protocol:            Kafka Consumer
Auth used:           None
Consumer group:      ${KAFKA_CONSUMER_GROUP_ID:validation-consumer-group}
Startup dependency:  NO - Consumer starts async after context init
Failure behavior:    Consumer polls indefinitely, logs errors
```

**✅ PROPERLY CONFIGURED:**
- Kubernetes deployment sets: `KAFKA_BOOTSTRAP_SERVERS=kafka:19092`

---

## STEP 2: KUBERNETES DNS & SERVICE NAME VERIFICATION

### ✅ CORRECT MAPPINGS:
| Service Name (K8s) | DNS Hostname in Code | Port | Status |
|-------------------|---------------------|------|--------|
| postgres | postgres | 5432 | ✅ MATCH |
| rabbitmq | rabbitmq | 5672, 5552 | ✅ MATCH |
| kafka | kafka | 19092 | ✅ MATCH |
| schema-registry | schema-registry | 8081 | ✅ MATCH |
| redis | redis | 6379 | ✅ MATCH |
| trade-capture | trade-capture | 8082 | ✅ MATCH |
| simulation | simulation | 4000 | ✅ MATCH |
| validation-service | validation-service | 8080 | ✅ MATCH |

### 🔴 CRITICAL DNS ISSUES:

**ISSUE #4: Simulation Service - Hardcoded Localhost**
```yaml
# pms-simulation/src/main/resources/application.yaml
datasource:
  url: jdbc:postgresql://localhost:5432/pmsdb  # ❌ HARDCODED
```

**Required Fix:**
```yaml
datasource:
  url: jdbc:postgresql://${DB_HOST:localhost}:5432/${DB_NAME:pmsdb}
```

Then add to Kubernetes deployment:
```yaml
env:
- name: DB_HOST
  value: "postgres"
- name: DB_NAME
  value: "pmsdb"
```

---

## STEP 3: PORT & PROTOCOL ALIGNMENT VERIFICATION

### RabbitMQ Port Confusion Audit
```
Service: rabbitmq
Exposed Ports in K8s:
  - 5672: AMQP protocol (NOT USED by applications)
  - 15672: Management UI (NOT USED)
  - 5552: Stream protocol (USED by simulation & trade-capture) ✅
  
Application Expectations:
  - simulation: Uses RABBITMQ_STREAM_PORT=5552 ✅
  - trade-capture: Uses APP_RABBIT_STREAM_PORT=5552 ✅
  
Docker Command in K8s:
  - rabbitmq-plugins enable rabbitmq_stream ✅
  - Port 5552 exposed ✅
```

**✅ STATUS:** RabbitMQ Stream ports correctly aligned

---

### Kafka Listener Confusion Audit
```
Kafka Deployment Environment:
KAFKA_LISTENERS: 
  PLAINTEXT://0.0.0.0:9092
  PLAINTEXT_INTERNAL://0.0.0.0:19092
  CONTROLLER://0.0.0.0:9093

KAFKA_ADVERTISED_LISTENERS:
  PLAINTEXT://localhost:9092        ❌ WRONG for K8s
  PLAINTEXT_INTERNAL://kafka:19092  ✅ CORRECT

Application Connections:
  - trade-capture: kafka:19092 ✅
  - validation: kafka:19092 ✅
  - simulation: localhost:9092 ❌ (falls back from default)
```

**🔴 CRITICAL ISSUE #5: Kafka PLAINTEXT Listener**
- `PLAINTEXT://localhost:9092` is advertised but not accessible in K8s
- Applications should ONLY use `kafka:19092`
- **Simulation service missing KAFKA_BOOTSTRAP_SERVERS env var**

**Required Fix for simulation deployment:**
```yaml
env:
- name: KAFKA_BOOTSTRAP_SERVERS  # ❌ MISSING
  value: "kafka:19092"
- name: SCHEMA_REGISTRY_URL       # ❌ MISSING
  value: "http://schema-registry:8081"
```

---

## STEP 4: CREDENTIAL CONSISTENCY REPORT

| Service | Username | Password | Source | K8s Match |
|---------|----------|----------|--------|-----------|
| PostgreSQL | pms | pms | docker-compose | ✅ |
| RabbitMQ | guest | guest | hardcoded | ✅ |
| Kafka | none | none | unauthenticated | ✅ |
| Redis | none | none | unauthenticated | ✅ |
| Schema Registry | none | none | unauthenticated | ✅ |

**✅ STATUS:** All credentials consistent between docker-compose and Kubernetes

**⚠️ SECURITY WARNING:**
- Production should NOT use:
  - `guest/guest` for RabbitMQ
  - `pms/pms` for PostgreSQL
  - Unauthenticated Kafka/Redis

---

## STEP 5: STARTUP & READINESS ASSUMPTIONS

### Startup Order Dependencies

```
Required Order (Logical):
1. postgres ────┐
2. rabbitmq ────┼─→ simulation
3. kafka ───────┼─→ trade-capture ─→ validation
4. schema-registry─┘
5. redis ───────────→ validation
```

### Kubernetes Reality:
```
ALL PODS START IN PARALLEL
No guaranteed order
DNS resolves before services ready
```

### Application Behavior Analysis:

#### ❌ SIMULATION (FAILS FAST)
```java
@PostConstruct
public void init() {
    // This runs during Spring context initialization
    env = createEnvironmentWithRetry(host);  // Retries 10 times, then crashes
}
```
**Failure Mode:**
- If RabbitMQ not ready after 30 seconds (10 retries × 3s) → Pod crashes
- CrashLoopBackOff until RabbitMQ is ready
- **NOT RESILIENT**

#### ❌ TRADE-CAPTURE (FAILS FAST)
```java
@Override
public void start() {
    this.consumer = environment.consumerBuilder()
            .stream(rabbitConfig.getStreamName())
            .build();  // ❌ No retry logic
}
```
**Failure Mode:**
- SmartLifecycle.start() called during context init
- If RabbitMQ not ready → RuntimeException → Pod crashes
- **NOT RESILIENT**

#### ✅ VALIDATION (MORE RESILIENT)
- Kafka consumer starts async
- If Kafka unavailable → consumer polls/retries automatically
- **RESILIENT** (but may log errors)

---

## STEP 6: CONNECTION REFUSED ROOT CAUSE ANALYSIS

### Predicted Failure Scenarios in Kubernetes:

#### Scenario 1: RabbitMQ Not Ready
```
Pod: simulation
Error: Failed to connect to RabbitMQ Stream after retries
Cause: RabbitMQ pod starting, port 5552 not listening yet
Why K8s Rejected: TCP connection refused (port not open)
Solution: Add init container OR implement exponential backoff
```

#### Scenario 2: PostgreSQL Not Ready  
```
Pod: trade-capture, validation-service, simulation
Error: org.postgresql.util.PSQLException: Connection refused
Cause: Postgres pod initializing database
Why K8s Rejected: Port 5432 open but PostgreSQL not accepting connections
Solution: Add readiness probe + retry logic in DataSource config
```

#### Scenario 3: Kafka Not Ready
```
Pod: trade-capture (producer), validation (consumer)
Error: org.apache.kafka.common.errors.TimeoutException
Cause: Kafka broker in startup phase
Why K8s Rejected: Port 19092 open but Kafka controller not ready
Solution: Kafka consumer auto-retries ✅, Producer may need circuit breaker
```

#### Scenario 4: Schema Registry Not Ready
```
Pod: trade-capture
Error: io.confluent.kafka.schemaregistry.client.rest.exceptions.RestClientException
Cause: Schema Registry waiting for Kafka
Why K8s Rejected: HTTP 500 or connection refused
Solution: Producer retries serialization failures
```

#### Scenario 5: Redis Not Ready
```
Pod: validation-service
Error: io.lettuce.core.RedisConnectionException: Unable to connect to redis:6379
Cause: Redis pod initializing modules
Why K8s Rejected: Port 6379 not listening or LOADING state
Solution: Configure Spring Boot to tolerate Redis failures
```

---

## STEP 7: CORRECTED KUBERNETES YAML

### 🔴 CRITICAL FIXES REQUIRED:

#### Fix #1: Update Simulation Deployment
```yaml
# pms-infra/simulation/deployment.yaml
env:
- name: RABBITMQ_HOST
  value: "rabbitmq"
- name: RABBITMQ_STREAM_PORT
  value: "5552"
- name: RABBITMQ_STREAM_NAME
  value: "trade-stream"
# 🔴 ADD THESE MISSING ENV VARS:
- name: DB_HOST                          # ❌ MISSING
  value: "postgres"
- name: DB_NAME                          # ❌ MISSING
  value: "pmsdb"
- name: KAFKA_BOOTSTRAP_SERVERS          # ❌ MISSING  
  value: "kafka:19092"
- name: SCHEMA_REGISTRY_URL              # ❌ MISSING
  value: "http://schema-registry:8081"
```

#### Fix #2: Update Kafka Deployment
```yaml
# pms-infra/kafka/deployment.yaml
env:
- name: KAFKA_ADVERTISED_LISTENERS
  # 🔴 REMOVE localhost:9092, it's unreachable in K8s
  value: "PLAINTEXT_INTERNAL://kafka:19092"  # Only use internal listener
```

#### Fix #3: Add Init Containers (OPTIONAL but RECOMMENDED)
```yaml
# Example for trade-capture
spec:
  initContainers:
  - name: wait-for-postgres
    image: busybox:1.36
    command: ['sh', '-c', 'until nc -z postgres 5432; do echo waiting for postgres; sleep 2; done']
  - name: wait-for-rabbitmq
    image: busybox:1.36
    command: ['sh', '-c', 'until nc -z rabbitmq 5552; do echo waiting for rabbitmq; sleep 2; done']
  - name: wait-for-kafka
    image: busybox:1.36
    command: ['sh', '-c', 'until nc -z kafka 19092; do echo waiting for kafka; sleep 2; done']
```

---

## SUMMARY OF CRITICAL ISSUES

| # | Issue | Impact | Severity | Fix Required |
|---|-------|--------|----------|--------------|
| 1 | Simulation uses System.getenv() fallback to localhost | RabbitMQ connection fail | 🔴 HIGH | Update application.yaml + K8s env |
| 2 | Simulation hardcodes localhost for PostgreSQL | Database connection fail | 🔴 CRITICAL | Update application.yaml + K8s env |
| 3 | Kafka advertises localhost:9092 | Confusing but apps use :19092 | ⚠️ MEDIUM | Clean up Kafka config |
| 4 | No retry logic in RabbitMQ connection (trade-capture) | CrashLoopBackOff on startup | 🔴 HIGH | Add init containers OR retry |
| 5 | Missing Kafka env vars for simulation | Kafka connection fail | 🔴 HIGH | Add K8s env vars |
| 6 | No startup order guarantees | Race conditions | 🔴 HIGH | Add init containers |

---

## RECOMMENDED ACTIONS (Priority Order)

### 🔥 IMMEDIATE (Must Fix Before Deploy):
1. **Update `pms-simulation/src/main/resources/application.yaml`:**
   - Change PostgreSQL URL to use `${DB_HOST:localhost}`
   - Rebuild Docker image

2. **Update `pms-infra/simulation/deployment.yaml`:**
   - Add `DB_HOST`, `DB_NAME`, `KAFKA_BOOTSTRAP_SERVERS`, `SCHEMA_REGISTRY_URL`

3. **Update `pms-infra/kafka/deployment.yaml`:**
   - Remove `PLAINTEXT://localhost:9092` from `KAFKA_ADVERTISED_LISTENERS`

### ⚠️ HIGH PRIORITY (Prevent CrashLoops):
4. Add init containers to all application deployments
5. Add readiness probes to infrastructure services

### 📊 MEDIUM PRIORITY (Improve Resilience):
6. Implement exponential backoff in RabbitStreamProducer
7. Add Spring Retry to database connections
8. Configure Redis connection timeout/fallback

---

**END OF AUDIT**
