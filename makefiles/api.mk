# -------------------------------
#  API commands
# -------------------------------

RUN_API=uvicorn src.api.main:app

# -------------------------------
#  API local commands
# -------------------------------

api-run:
	$(MLFLOW_ENV) $(PYTHON) -m $(RUN_API)

# Alias usado no README
run-api: api-run

api-predict:
	@curl -X POST "http://localhost:8000/api/v1/predict" \
		-H "Content-Type: application/json" \
		-d '{"title":"$(title)","message":"$(message)"}'

# -------------------------------
#  API Docker
# -------------------------------

API_IMAGE       = tutoria-mlops-api:latest
API_DOCKERFILE  = docker/api.Dockerfile
API_PORT        = 8010
API_MODEL_PATH  = $(PWD)/data/model
API_LOCALHOST   = http://host.docker.internal

define API_DOCKER_RUN
	mkdir -p $(API_MODEL_PATH)
	docker run --rm \
		-p $(API_PORT):8000 \
		-e MLFLOW_TRACKING_URI="$(API_LOCALHOST):$(MLFLOW_PORT)" \
		-e ALLOW_RUNTIME_MODEL_DOWNLOAD=true \
		-v $(API_MODEL_PATH):/app/data/model \
		$(API_IMAGE)
endef

docker-api-build:
	docker build -f $(API_DOCKERFILE) -t $(API_IMAGE) .

docker-api-run:
	$(API_DOCKER_RUN)
