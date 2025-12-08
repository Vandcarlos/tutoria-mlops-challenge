# -------------------------------
#  Monitoring commands
# -------------------------------

MONITORING_REFERENCE=src.monitoring.generate_reference_predictions
MONITORING_DRIFT=src.monitoring.generate_drift_reports

# -------------------------------
#  Monitoring local commands
# -------------------------------

# Gera reference_predictions.parquet (baseline de drift)
monitoring-generate:
	$(MLFLOW_ENV) $(PYTHON) -m $(MONITORING_REFERENCE)

# Gera relatórios Evidently de drift
monitoring-drift:
	$(MLFLOW_ENV) $(PYTHON) -m $(MONITORING_DRIFT)

# Target legado apontando para drift (mantido por compatibilidade)
monitoring-generate-report: monitoring-drift

# -------------------------------
#  Monitoring Docker
# -------------------------------

MONITORING_IMAGE      = tutoria-mlops-monitoring:latest
MONITORING_DOCKERFILE = docker/monitoring.Dockerfile
MONITORING_LOCALHOST  = http://host.docker.internal

define MONITORING_DOCKER_RUN
	mkdir -p data/docker
	docker run --rm \
		-e MLFLOW_TRACKING_URI="$(MONITORING_LOCALHOST):${MLFLOW_PORT}" \
		-v $(PWD)/data/docker:/app/data \
		$(MONITORING_IMAGE)
endef

docker-monitoring-build:
	docker build -f $(MONITORING_DOCKERFILE) -t $(MONITORING_IMAGE) .

docker-monitoring-generate:
	$(MONITORING_DOCKER_RUN) $(MONITORING_REFERENCE)

docker-monitoring-generate-report:
	$(MONITORING_DOCKER_RUN) $(MONITORING_DRIFT)
