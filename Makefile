PYTHON=python3

MLFLOW_PORT=5500
MLFLOW_URI=http://localhost:$(MLFLOW_PORT)

# -------------------------------
#  Helpers
# -------------------------------

define ML_IS_UP
	$(shell curl -s $(MLFLOW_URI)/api/2.0/mlflow/experiments/list >/dev/null 2>&1 && echo "up")
endef

ifeq ($(call ML_IS_UP),up)
	MLFLOW_ENV=MLFLOW_TRACKING_URI=$(MLFLOW_URI)
else
	MLFLOW_ENV=
endif

# -------------------------------
#  PHONY
# -------------------------------
.PHONY: \
	mlflow-up mlflow-down mlflow-status \
	airflow-up airflow-down \
	lint quality test \
	model-ingest model-split-batches model-preprocess-batch model-train model-evaluate model-predict \
	model-pipeline model-pipeline-ingest model-pipeline-train \
	docker-model-build docker-model-ingest docker-model-split-batches docker-model-preprocess-batch \
	docker-model-train docker-model-evaluate docker-model-pipeline-ingest docker-model-pipeline-train docker-model-predict \
	api-run run-api api-predict docker-api-build docker-api-run \
	monitoring-generate monitoring-drift monitoring-generate-report \
	docker-monitoring-build docker-monitoring-generate docker-monitoring-generate-report \
	build-all

include makefiles/core.mk
include makefiles/model.mk
include makefiles/api.mk
include makefiles/monitoring.mk
