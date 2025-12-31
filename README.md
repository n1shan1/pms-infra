# PMS Infrastructure - Simple Kubernetes Setup

This folder contains minimal Kubernetes manifests to run the PMS system on a local Kubernetes cluster.

## ⚠️ IMPORTANT: Networking Fixes Applied

**READ THESE FIRST:**
- [`NETWORKING_AUDIT.md`](./NETWORKING_AUDIT.md) - Complete networking audit with issue analysis
- [`FIXES_APPLIED.md`](./FIXES_APPLIED.md) - Summary of fixes and testing guide

**Critical fixes included:**
- ✅ Init containers added to prevent connection-refused errors
- ✅ Fixed Kafka advertised listeners for Kubernetes
- ✅ Added missing environment variables for simulation service
- ✅ Proper startup order dependencies

---

## Folder Structure

```
pms-infra/
├── namespace.yaml              # PMS namespace
├── postgres/                   # PostgreSQL database
│   ├── deployment.yaml
│   └── service.yaml           # Includes PVC
├── rabbitmq/                   # RabbitMQ with stream plugin
│   ├── deployment.yaml
│   └── service.yaml           # Includes PVC
├── kafka/                      # Kafka broker (KRaft mode)
│   ├── deployment.yaml
│   └── service.yaml           # Includes PVC
├── schema-registry/            # Confluent Schema Registry
│   ├── deployment.yaml
│   └── service.yaml
├── redis/                      # Redis with modules
│   ├── deployment.yaml
│   └── service.yaml           # Includes PVC
├── simulation/                 # PMS Simulation service
│   ├── deployment.yaml
│   └── service.yaml
├── trade-capture/              # Trade Capture service
│   ├── deployment.yaml
│   └── service.yaml
├── validation/                 # Validation service
│   ├── deployment.yaml
│   └── service.yaml
└── README.md                   # This file
```

## Prerequisites

1. **Local Kubernetes cluster** running (Docker Desktop or Minikube)
2. **Docker images built** for application services:
   - `pms-simulation:latest`
   - `trade-capture:latest`
   - `validation-service:latest`

### Build Docker Images

Before deploying, build the application images:

```bash
# Build simulation service
cd pms-simulation
docker build -t pms-simulation:latest .

# Build trade-capture service
cd ../pms-trade-capture
docker build -t trade-capture:latest .

# Build validation service
cd ../pms-validation
docker build -t validation-service:latest -f docker/Dockerfile .
```

## Deploy Everything

Apply all manifests at once:

```bash
kubectl apply -f pms-infra/
```

This will create:
- Namespace: `pms`
- Infrastructure: Postgres, RabbitMQ, Kafka, Schema Registry, Redis
- Applications: Simulation, Trade Capture, Validation

## Check Status

Check all pods:

```bash
kubectl get pods -n pms
```

Check all services:

```bash
kubectl get services -n pms
```

Check persistent volume claims:

```bash
kubectl get pvc -n pms
```

## View Logs

View logs for a specific service:

```bash
# Trade Capture
kubectl logs -n pms -l app=trade-capture -f

# Simulation
kubectl logs -n pms -l app=simulation -f

# Validation
kubectl logs -n pms -l app=validation-service -f

# Kafka
kubectl logs -n pms -l app=kafka -f
```

## Delete Everything

Remove all resources:

```bash
kubectl delete namespace pms
```

This will delete the namespace and all resources inside it.

## Service Communication

Services communicate using ClusterIP DNS names:

- PostgreSQL: `postgres:5432`
- RabbitMQ: `rabbitmq:5672` (AMQP), `rabbitmq:5552` (Stream)
- Kafka: `kafka:19092` (internal), `kafka:9092` (external)
- Schema Registry: `schema-registry:8081`
- Redis: `redis:6379`
- Simulation: `simulation:4000`
- Trade Capture: `trade-capture:8082`
- Validation: `validation-service:8080`

## Notes

- All deployments use exactly 1 replica
- No health checks, resource limits, or scaling
- Uses local Docker images with `imagePullPolicy: Never`
- Persistent volumes for stateful services (Postgres, RabbitMQ, Kafka, Redis)
- All services run in the `pms` namespace
