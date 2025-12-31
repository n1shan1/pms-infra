# Kafka & Schema Registry Fix Summary

## Problem
Confluent Docker images (Kafka & Schema Registry) were crashing in Kubernetes with:
- `port is deprecated. Please use KAFKA_ADVERTISED_LISTENERS instead`
- `stream closed: EOF`
- Exit code 1 within 1-2 seconds of startup

## Root Cause
**Kubernetes Service Environment Variable Collision**

When you name a Kubernetes Service `kafka` or `schema-registry`, the cluster automatically injects environment variables:
- `KAFKA_PORT=tcp://10.x.x.x:9092`
- `SCHEMA_REGISTRY_PORT=tcp://10.x.x.x:8081`

The Confluent images detect these `*_PORT` variables and assume you're using deprecated configuration, causing them to shut down.

## Solution Applied

### 1. Kafka Deployment (`base/kafka/deployment.yaml`)
```yaml
spec:
  template:
    spec:
      enableServiceLinks: false  # Prevent K8s from injecting service variables
      hostname: kafka
      containers:
      - name: kafka
        image: confluentinc/cp-kafka:7.5.0
        command:
          - /bin/bash
          - -c
          - |
            unset KAFKA_PORT
            unset KAFKA_SERVICE_PORT
            unset PORT
            /etc/confluent/docker/run
```

**Key Configuration:**
- `KAFKA_ADVERTISED_LISTENERS: "PLAINTEXT://kafka:9092,PLAINTEXT_INTERNAL://kafka:19092"`
- `KAFKA_CONTROLLER_QUORUM_VOTERS: "1@localhost:9093"` (localhost for controller)
- Both cluster IDs set: `KAFKA_CLUSTER_ID` and `CLUSTER_ID`

### 2. Schema Registry Deployment (`base/schema-registry/deployment.yaml`)
```yaml
spec:
  template:
    spec:
      enableServiceLinks: false
      hostname: schema-registry
      containers:
      - name: schema-registry
        image: confluentinc/cp-schema-registry:7.5.0
        command:
          - /bin/bash
          - -c
          - |
            unset SCHEMA_REGISTRY_PORT
            unset SCHEMA_REGISTRY_SERVICE_PORT
            unset PORT
            /etc/confluent/docker/run
```

**Key Configuration:**
- `SCHEMA_REGISTRY_KAFKASTORE_BOOTSTRAP_SERVERS: "PLAINTEXT://kafka:19092"`
- `SCHEMA_REGISTRY_LISTENERS: "http://0.0.0.0:8081"`

## Results

### Before Fix
```
kafka                    0/1   CrashLoopBackOff
schema-registry          0/1   CrashLoopBackOff
trade-capture            0/1   Init:2/4 (waiting for kafka)
validation-service       0/1   Init:2/4 (waiting for kafka)
```

### After Fix
```
kafka                    1/1   Running
schema-registry          1/1   Running
postgres                 1/1   Running
rabbitmq                 1/1   Running
redis                    1/1   Running
simulation               1/1   Running
trade-capture            1/1   Running (processing trades successfully)
validation-service       1/1   Running
```

## Verification

### Kafka Logs
```
[KafkaRaftServer nodeId=1] Kafka Server started
[BrokerLifecycleManager id=1] The broker has been unfenced. Transitioning from RECOVERY to RUNNING.
Awaiting socket connections on 0.0.0.0:9092
Awaiting socket connections on 0.0.0.0:19092
```

### Schema Registry Logs
```
Server started, listening for requests...
Schema Registry version: 7.5.0
```

### Trade-Capture Application
```
OutboxDispatcher: Portfolio xxx: Marked X events as SENT
BatchPersistenceService: Message xxx saved to DLQ
```

## Best Practices for Big Teams

1. **Always use `enableServiceLinks: false`** in production Kubernetes deployments
2. **Use command overrides to `unset` problematic variables** for Confluent images
3. **Match docker-compose configuration** when migrating to Kubernetes:
   - Use same listener names (PLAINTEXT, PLAINTEXT_INTERNAL)
   - Use same ports (9092 external, 19092 internal, 9093 controller)
   - Keep hostname settings consistent

4. **For other Confluent components** (Connect, Control Center), apply the same pattern:
   ```yaml
   command:
     - /bin/bash
     - -c
     - |
       unset <COMPONENT>_PORT
       unset <COMPONENT>_SERVICE_PORT
       /etc/confluent/docker/run
   ```

## Related Issues Fixed
- Init containers now properly wait for Kafka and Schema Registry
- Applications can connect to Kafka on port 19092 (internal)
- Schema Registry successfully stores schemas in Kafka
- Outbox pattern working correctly with Kafka publication

## Date Fixed
December 31, 2025
