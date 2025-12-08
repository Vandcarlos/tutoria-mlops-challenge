# -------------------------------
#  Infrastructure (MLflow)
# -------------------------------

mlflow-up:
	docker compose -f mlflow/docker-compose.yml up -d

mlflow-down:
	docker compose -f mlflow/docker-compose.yml down

mlflow-status:
	@echo "MLflow status: $(call ML_IS_UP)"

# -------------------------------
#  Infrastructure (Airflow)
# -------------------------------

airflow-up:
	docker compose -f airflow/docker-compose.yml up -d

airflow-down:
	docker compose -f airflow/docker-compose.yml down

# -------------------------------
#  Quality / Tests
# -------------------------------

lint:
	ruff format .
	ruff check src --fix
	ruff check src

quality: lint test

test:
	$(PYTHON) -m pytest --cov=. --cov-branch

# -------------------------------
#  Build helpers
# -------------------------------

build-all: docker-model-build docker-api-build docker-monitoring-build
	@echo "Build de todas as imagens (model, api, monitoring) concluído."