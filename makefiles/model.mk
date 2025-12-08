# -------------------------------
#  Model commands (Python modules)
# -------------------------------

INGEST=src.model.data.ingest
SPLIT_BATCHES=src.model.data.split_batches
PREPROCESS_BATCH=src.model.pipeline.preprocess_batch $(batch)
TRAIN=src.model.pipeline.train --batches $(batches)
EVALUATE=src.model.pipeline.evaluate --model_version "$(model_version)"
PREDICT=src.model.utilities.predict --title "$(title)" --message "$(message)" --model_version "$(model_version)"

# -------------------------------
#  Model local commands
# -------------------------------

model-ingest:
	$(MLFLOW_ENV) $(PYTHON) -m $(INGEST)

model-split-batches:
	$(MLFLOW_ENV) $(PYTHON) -m $(SPLIT_BATCHES)

model-preprocess-batch:
	$(MLFLOW_ENV) $(PYTHON) -m $(PREPROCESS_BATCH)

model-train:
	$(MLFLOW_ENV) $(PYTHON) -m $(TRAIN)

model-evaluate:
	$(MLFLOW_ENV) $(PYTHON) -m $(EVALUATE)

model-predict:
	$(MLFLOW_ENV) $(PYTHON) -m $(PREDICT)

# -------------------------------
#  Model local pipeline commands
# -------------------------------

# Pipeline completo: ingest → split → preprocess(batch) → train → evaluate
# Uso: make model-pipeline batch=0
model-pipeline: batches=$(batch)
model-pipeline:
	$(MLFLOW_ENV) $(PYTHON) -m $(INGEST)
	$(MLFLOW_ENV) $(PYTHON) -m $(SPLIT_BATCHES)
	$(MLFLOW_ENV) $(PYTHON) -m $(PREPROCESS_BATCH)
	$(MLFLOW_ENV) $(PYTHON) -m $(TRAIN)
	$(MLFLOW_ENV) $(PYTHON) -m $(EVALUATE)
	@echo "Pipeline [MODEL] completa para batch=$(batch)."

model-pipeline-ingest:
	$(MLFLOW_ENV) $(PYTHON) -m $(INGEST)
	$(MLFLOW_ENV) $(PYTHON) -m $(SPLIT_BATCHES)
	@echo "Pipeline [INGEST] completa finalizada com sucesso."

model-pipeline-train: batches=$(batch)
model-pipeline-train:
	$(MLFLOW_ENV) $(PYTHON) -m $(PREPROCESS_BATCH)
	$(MLFLOW_ENV) $(PYTHON) -m $(TRAIN)
	$(MLFLOW_ENV) $(PYTHON) -m $(EVALUATE)
	@echo "Pipeline [TRAIN] completa finalizada com sucesso para batch=$(batch)."

# -------------------------------
#  Model Docker
# -------------------------------

MODEL_IMAGE      = tutoria-mlops-model:latest
MODEL_DOCKERFILE = docker/model.Dockerfile
MODEL_LOCALHOST  = http://host.docker.internal
MLFLOW_EXP_NAME  = amazon-reviews-training

define MODEL_DOCKER_RUN
	mkdir -p data/docker
	docker run --rm \
		-e MLFLOW_TRACKING_URI="$(MODEL_LOCALHOST):${MLFLOW_PORT}" \
		-e MLFLOW_EXPERIMENT_NAME="$(MLFLOW_EXP_NAME)" \
		-v $(PWD)/data/docker:/app/data \
		$(MODEL_IMAGE)
endef

docker-model-build:
	docker build -f $(MODEL_DOCKERFILE) -t $(MODEL_IMAGE) .

docker-model-ingest:
	$(MODEL_DOCKER_RUN) $(INGEST)

docker-model-split-batches:
	$(MODEL_DOCKER_RUN) $(SPLIT_BATCHES)

docker-model-preprocess-batch:
	$(MODEL_DOCKER_RUN) $(PREPROCESS_BATCH)

docker-model-train:
	$(MODEL_DOCKER_RUN) $(TRAIN)

docker-model-evaluate:
	$(MODEL_DOCKER_RUN) $(EVALUATE)

docker-model-pipeline-ingest:
	$(MODEL_DOCKER_RUN) $(INGEST)
	$(MODEL_DOCKER_RUN) $(SPLIT_BATCHES)
	@echo "Pipeline [INGEST] (Docker) completa finalizada com sucesso."

docker-model-pipeline-train: batches=$(batch)
docker-model-pipeline-train:
	$(MODEL_DOCKER_RUN) $(PREPROCESS_BATCH)
	$(MODEL_DOCKER_RUN) $(TRAIN)
	$(MODEL_DOCKER_RUN) $(EVALUATE)
	@echo "Pipeline [TRAIN] (Docker) completa finalizada com sucesso para batch=$(batch)."

docker-model-predict:
	$(MODEL_DOCKER_RUN) $(PREDICT)
