# tutoria-mlops-challenge

Este repositório contém a implementação completa do desafio final da Tutoria MLOps, com o objetivo de construir um **pipeline de Machine Learning reprodutível, rastreável, versionado e pronto para produção**, seguindo boas práticas de MLOps Nível 0 → Nível 1.

O projeto envolve:

* ingestão e preparação de dados de sentimento da Amazon (Kaggle),
* versionamento e armazenamento em S3,
* treinamento e rastreamento de modelos com MLflow,
* deploy de API de inferência na AWS (ECS Fargate atrás de um ALB),
* simulação de retraining em batch via Airflow,
* infraestrutura como código com Terraform,
* CI/CD com GitHub Actions e OIDC.

---

# 🧩 Premissas

* Linguagem principal: **Python 3.10+**
* Dataset: **Amazon Reviews (Kaggle: `kritanjalijain/amazon-reviews`)**, binário (`polarity`)
* Armazenamento de dados: **S3** (dados brutos, batches, processados, monitoramento)
* MLflow:

  * **Fase inicial:** execução local via `mlflow/docker-compose.yml` (Postgres + tracking server)
  * **Fase avançada:** servidor MLflow em ECS Fargate (infra em `infra/envs/prod/mlflow`)
  * Artifact store: **S3** (via Terraform)
* Airflow:

  * Executado **localmente via Docker** (`airflow/docker-compose.yml`)
  * Orquestra pipelines locais **ou** remotos (ECS Tasks) via `ECSOperator`
* API de inferência: **FastAPI** + Docker + AWS ECS Fargate
* Infraestrutura via **Terraform** usando OIDC para GitHub Actions:

  * `infra/bootstrap` para roles/TF state
  * `infra/modules` para módulos genéricos (VPC, ECS, ALB, ECR, RDS, S3, IAM, etc.)
  * `infra/envs/prod` para instâncias concretas (mlflow, api, model, monitoring, data_bucket, shared)
* Dataset dividido em **10 batches** (`DATASET_SPLIT_COUNT`, default 10) para simular ingestão semanal
* Treinamento e serving em **containers dedicados** (model/api/monitoring); scripts de data engineering podem rodar local ou dentro desses containers, conforme Makefile

---

# 📅 Planejamento do Projeto (Fases Evolutivas)

A execução segue uma progressão clara:

---

## ✔ Fase 1 — EDA e Baselines (Notebook)

Objetivo: entender os dados e selecionar o modelo baseline.

### MLflow Setup (local)

* Stack local em `mlflow/docker-compose.yml`:

  * serviço `postgres` (backend store),
  * serviço `mlflow` (UI + tracking + artifacts S3/local).
* UI disponível em `http://localhost:5500` (via Makefile / variáveis `MLFLOW_PORT`, `MLFLOW_URI`).
* Execuções locais usam `MLFLOW_TRACKING_URI` definido dinamicamente no `Makefile`.

### `notebooks/eda_01.ipynb`

* Baixa uma amostra do dataset via `kagglehub`.
* Explora:

  * distribuição de classes (`polarity`),
  * tamanhos de textos,
  * exemplos de reviews.
* Cria coluna derivada:

  * `full_text = title + " " + text` (unificação dos campos textuais).
* Testa modelos lineares com TF-IDF:

  * **TF-IDF + LogisticRegression**,
  * **TF-IDF + LinearSVC**.
* Avalia métricas:

  * Accuracy,
  * Precision,
  * Recall,
  * F1-Macro,
  * Confusion Matrix.
* Seleciona o modelo **LogisticRegression + TF-IDF** como “v1”.
* Registra experimentos e métricas no MLflow local.

---

## ✔ Fase 2 — Data Pipeline (Scripts Modulares)

Transformar o código do notebook em scripts reusáveis e rastreáveis.

### Configuração central de dados e ambiente

#### `src/model/config.py`

* Centraliza **paths** e **parâmetros** de dados/modelo:

  * Dataset local:

    * `DATASET_LOCAL_PATH` (default `./data`),
    * `DATASET_RAW_PATH` (`./data/raw`),
    * `DATASET_RAW_TRAIN_PARQUET`, `DATASET_RAW_TEST_PARQUET`,
    * `DATASET_BATCH_PATH` (`./data/batches`),
    * `DATASET_PROCESSED_PATH` (`./data/processed`).
  * Colunas:

    * `DATASET_POLARITY_COLUMN = "polarity"`,
    * `DATASET_TITLE_COLUMN = "title"`,
    * `DATASET_MESSAGE_COLUMN = "message"`,
    * `DATASET_FULL_TEXT_COLUMN = "full_text"`.
  * Dataset no Kaggle:

    * `KAGGLE_DATASET_NAME = "kritanjalijain/amazon-reviews"`,
    * `KAGGLE_DATASET_TRAIN_FILENAME = "train.csv"`,
    * `KAGGLE_DATASET_TEST_FILENAME = "test.csv"`.
  * Batch split:

    * `DATASET_SPLIT_COUNT` (padrão `10`),
    * helpers para `DATASET_BATCH_ITEM_PATH` etc.
  * Integração com S3:

    * `S3_DATA_BUCKET`,
    * `S3_DATA_PREFIX` (`amazon-reviews`),
    * chaves como `S3_DATA_KEY_RAW_TRAIN`, `S3_DATA_KEY_BATCH_ITEM`, etc.
  * Nome do modelo no MLflow:

    * `MLFLOW_MODEL_NAME = "sentiment-logreg-tfidf"`.

---

### Ingestão de dados

#### `src/model/data/ingest.py`

Responsável por:

* Baixar os dados do Kaggle via `kagglehub`:

  * `train.csv`,
  * `test.csv`.
* Converter para Parquet:

  * `data/raw/train.parquet`,
  * `data/raw/test.parquet`.
* Logar metadados no MLflow:

  * nome do dataset (`KAGGLE_DATASET_NAME`),
  * paths de entrada/saída,
  * quantidade de linhas.
* Integração com S3 (quando `USE_S3_DATA = True`):

  * baixa arquivos brutos do S3 se já existirem,
  * faz upload dos Parquets para chaves em:

    * `amazon-reviews/raw/train.parquet`,
    * `amazon-reviews/raw/test.parquet`.
* Pode ser executado localmente ou dentro do container de **model**.

---

### Split em batches

#### `src/model/data/split_batches.py`

Responsável por:

* Ler o dataset de treino bruto:

  * `data/raw/train.parquet` (local ou a partir de S3 via `download_file_from_s3`).
* Dividir o conjunto de treino em `DATASET_SPLIT_COUNT` batches (por padrão 10):

  * salva arquivos como:

    * `data/batches/train_batch_0.parquet`,
    * `data/batches/train_batch_1.parquet`,
    * … até `train_batch_9.parquet`.
* Logar no MLflow:

  * número de batches,
  * tamanho dos batches,
  * paths de entrada/saída.
* Publicar batches em S3 (quando configurado) via `upload_file_to_s3`.

---

### Núcleo de pré-processamento (reutilizável)

#### `src/model/utilities/preprocess_core.py`

Responsável por encapsular o pré-processamento reutilizável:

* Função `_title_and_text_null_treatment(df)`:

  * remove linhas onde **ambos** `title` e `text` são nulos,
  * preenche nulos isolados com string vazia,
  * loga métricas de limpeza no MLflow (linhas removidas, etc.).
* Função `_build_full_text(df)`:

  * cria coluna `full_text` a partir de `title` e `message`,
  * remove ruídos simples (ex.: múltiplos espaços).
* Função pública `preprocess_df(df_raw)`:

  * aplica tratamento de nulos,
  * constrói `full_text`,
  * retorna `DataFrame` pronto para feature extraction.
* Este módulo é usado:

  * no pré-processamento em batch (`preprocess_batch.py`),
  * na CLI de predição (`utilities/predict.py`),
  * na etapa de referência de monitoramento (`generate_reference_predictions.py`).

---

## ✔ Fase 3 — Treinamento com MLflow (Nível 0 → 1)

Implementar um pipeline reprodutível e rastreável ponta a ponta.

### Pré-processamento em batch

#### `src/model/pipeline/preprocess_batch.py`

* Entrada: índice de batch (`batch_idx`).
* Passos:

  * resolve path do batch bruto:

    * `data/batches/train_batch_{batch_idx}.parquet`
    * ou baixa de S3 (`S3_DATA_KEY_BATCH_ITEM`) se necessário,
  * renomeia colunas para (`polarity`, `title`, `message`),
  * aplica `preprocess_df` de `utilities/preprocess_core.py`,
  * grava batch processado em:

    * `data/processed/train_batch_{batch_idx}.parquet`,
  * se `USE_S3_DATA`, faz upload do batch processado para S3 (`S3_DATA_KEY_PROCESSED_ITEM`).
* Loga no MLflow:

  * paths de input/output,
  * número de linhas processadas.
* Também pode ser chamado via **dispatcher** dentro do container de model.

---

### Treinamento e registro de modelo

#### `src/model/pipeline/train.py`

* Entradas:

  * argumento `--batches`:

    * vazio → descobre automaticamente todos `train_batch_*.parquet` em `data/processed`,
    * valor `k` → usa `0..k`,
    * valor `0 3 5` (lista) → usa apenas esses índices.
* Passos:

  * Lê todos os Parquets processados selecionados.
  * Realiza split 80/20 (train/val).
  * Monta um `sklearn.pipeline.Pipeline`:

    * `TfidfVectorizer` configurado via `TfidfParams` em `config.py`,
    * `LogisticRegression` (hiperparâmetros em `LogRegParams`).
  * Treina o modelo e loga:

    * métricas de classificação,
    * parâmetros do modelo e do vetorizer,
    * distribuições de labels.
  * Registra o modelo no **MLflow Model Registry**:

    * nome: `MLFLOW_MODEL_NAME` (default `sentiment-logreg-tfidf`),
    * gera `ModelVersion`,
    * marca tags (`batches_used`, etc.).
  * Define o estágio apropriado (por exemplo, `Production`) com base em política definida no código.
* Saída:

  * métrica de validação (F1, accuracy, etc.) no MLflow,
  * versão registrada no registry, usada posteriormente por API e monitoramento.

---

### Avaliação em conjunto de teste

#### `src/model/pipeline/evaluate.py`

* Garante a existência do test set processado:

  * se não existir `data/processed/test.parquet`,

    * lê `data/raw/test.parquet` (local/S3),
    * aplica `preprocess_df` de `preprocess_core`,
    * salva em `DATASET_PROCESSED_TEST_PATH`.
* Carrega o modelo:

  * versão explícita via `--model_version`, ou
  * versão em **Production** (via `shared.model_resolver`).
* Avalia no conjunto de teste:

  * usa coluna `full_text` como entrada,
  * calcula métricas (Accuracy, Precision, Recall, F1, matriz de confusão).
* Registra no MLflow:

  * métricas em `metrics`,
  * parâmetros relevantes (versão usada, batches, etc.),
  * opcionalmente artifacts (ex.: confusion matrix plot).

---

### CLI de predição

#### `src/model/utilities/predict.py`

* Interface de linha de comando para inferência offline:

  * argumentos:

    * `--title "..."`,
    * `--message "..."`,
    * `--model_version` opcional.
* Fluxo:

  * monta um `DataFrame` com `title`/`message`,
  * aplica `preprocess_df`,
  * resolve o modelo:

    * via `src.shared.model_resolver.resolve_model_uri` (Model Registry),
    * ou via diretório local configurado (`MODEL_PATH`).
  * executa o pipeline sklearn e converte a predição:

    * para `PredictionLabel` (enum em `src/shared/schemas/PredictionLabel.py`),
    * extrai probabilidades para calcular `confidence`.
* Saída:

  * imprime JSON com:

    * `prediction_label` (0/1 ou enum),
    * `prediction_label_name` (ex.: NEGATIVE / POSITIVE),
    * `confidence` em [0,1].

---

### Componentes compartilhados de infraestrutura

#### `src/shared/model_resolver.py`

* Define:

  * `MODEL_NAME` (nome lógico do modelo),
  * `DEFAIULT_STAGE = "Production"`.
* Funções:

  * `resolve_model_uri(version)`:

    * usa `MlflowClient` para resolver URI de um modelo no registry (versão específica ou estágio);
  * `load_model(version, model_local_path, allow_runtime_model_download)`:

    * tenta carregar um modelo de um diretório local em disco;
    * se não houver artefatos e `allow_runtime_model_download=True`,
      baixa os artefatos do MLflow (`mlflow.artifacts.download_artifacts`) e então carrega o Pipeline.

#### `src/shared/s3_utils.py`

* Funções para interação com S3:

  * `upload_file_to_s3(file_path, bucket, key)`,
  * `download_file_from_s3(bucket, key, file_path)`,
  * `download_folder_from_s3(bucket, folder_key, folder_path)`.
* Tratamento de erros:

  * `NoCredentialsError` e `ClientError` com mensagens amigáveis.
* Usado por:

  * ingest/split/preprocess/train/evaluate,
  * API (monitoring_logger),
  * scripts de monitoramento.

---

### Dispatcher de etapas em container

#### `src/model/dispatcher.py`

* Responsável por ler `STEP_NAME` (env var ou argumento CLI) e despachar para o módulo correto:

  * `ingest` → `src.model.data.ingest`,
  * `split_batches` → `src.model.data.split_batches`,
  * `preprocess_batch` → `src.model.pipeline.preprocess_batch`,
  * `train` → `src.model.pipeline.train`,
  * `evaluate` → `src.model.pipeline.evaluate`.
* Usado pelo container de **model** (Docker) e pelas DAGs do Airflow para executar steps reusando a mesma imagem.

---

## ✔ Fase 4 — Serving (API de Inferência)

Implementar API FastAPI que carrega o modelo do MLflow/S3 e expõe endpoint de predição.

### Configuração e modelos de request/response

#### `src/api/config.py`

* Define ambiente:

  * `ENVIRONMENT` (`local | prod | test`),
  * `MODEL_PATH` (diretório em disco para o modelo),
  * `MLFLOW_MODEL_VERSION` (opcional),
  * `ALLOW_RUNTIME_MODEL_DOWNLOAD` (se pode baixar o modelo do MLflow em runtime).
* Configuração de monitoramento:

  * `S3_DATA_BUCKET`, `S3_DATA_KEY_MONITORING`,
  * `USE_S3_DATA` para ativar upload de logs ao S3.

#### `src/api/schemas/PredictRequest.py` e `PredictResponse.py`

* `PredictRequest`:

  * define payload de entrada:

    * `title: str | None`,
    * `message: str | None`.
* `PredictResponse`:

  * define payload de saída:

    * `prediction_label` (enum `PredictionLabel`),
    * `confidence: float`.

---

### Aplicação FastAPI

#### `src/api/main.py`

* Função `create_app()`:

  * cria aplicação FastAPI com `lifespan` customizado:

    * na inicialização:

      * resolve e carrega o modelo (`load_model` de `shared.model_resolver`),
      * instancia `LocalPredictionLogger`,
      * anexa ambos em `app.state`.
  * inclui rotas da API em `/api/v1`.
* Objeto de aplicação:

  * `app = create_app()` (entrypoint para Uvicorn/Gunicorn).

#### `src/api/routes.py`

* Declara um `APIRouter` com:

  * dependência `get_model` para buscar o modelo em `app.state`,
  * dependência `get_prediction_logger` para buscar o logger de predições.
* Endpoint principal:

  * `POST /api/v1/predict`:

    * recebe `PredictRequest`,
    * chama `predict_sentiment` em `src/api/services.py`,
    * registra log de predição via `LocalPredictionLogger`,
    * retorna `PredictResponse`.

#### `src/api/services.py`

* Implementa a lógica de negócio da predição:

  * monta `full_text` a partir de `title`/`message`,
  * aplica o pipeline sklearn carregado (TF-IDF + LogReg),
  * traduz saída numérica para `PredictionLabel`,
  * calcula probabilidade/score (confidence),
  * lida com erros e casos de input vazio.

---

### Logging para monitoramento

#### `src/api/monitoring_logger.py`

* Classe `LocalPredictionLogger`:

  * constrói eventos com:

    * timestamp (`timestamp`),
    * `request_id` (UUID),
    * `title`, `message`,
    * `full_text`,
    * `predicted_label`, `predicted_label_name`,
    * `confidence`,
    * `latency_ms`.
  * grava cada evento em:

    * `monitoring/predictions/date=YYYY-MM-DD/prediction_<uuid>.json`.
  * quando `USE_S3_DATA=True`, envia o JSON também para S3:

    * prefixo `amazon-reviews/monitoring/predictions`.

---

### Container de serving

* `docker/api.Dockerfile`:

  * imagem da API FastAPI,
  * instala dependências de `requirements-api.txt`,
  * expõe porta HTTP configurada.
* Infraestrutura para deploy:

  * `infra/envs/prod/api`:

    * ECR para imagem da API,
    * ECS Service / Task Definition,
    * ALB (`alb.tf`) com listener/target group,
    * IAM roles e CloudWatch logs.
* A CI/CD em `.github/workflows`:

  * constrói e publica imagem da API em ECR,
  * aplica Terraform para o módulo `api`,
  * executa smoke tests (curl no endpoint `/health`/`/api/v1/predict`).

---

## ✔ Fase 5 — Monitoramento

Monitorar **drift de dados** e saúde da API a partir dos logs de predição.

### Configuração

#### `src/monitoring/config.py`

* Define paths locais:

  * `MONITORING_PREDICTIONS_PATH` (`./data/monitoring/predictions`),
  * `MONITORING_REPORTS_FOLDER_PATH` (`./data/monitoring/reports`),
  * `MONITORING_REPORT_PATH` (`prediction_drift_report.html`),
  * `REFERENCE_PREDICTIONS_PATH` (Parquet com referência).
* Integração com S3:

  * `S3_DATA_KEY_MONITORING_PREDICTIONS`,
  * `S3_DATA_KEY_MONITORING_REPORTS_ITEM`,
  * `S3_DATA_KEY_MONITORING_REFERENCE`,
  * chaves para `raw/test` e `processed/test`.
* Janela de monitoramento:

  * `MONITORING_LOOKBACK_DAYS` → recorte dos logs recentes.

---

### Leitura de logs de predição

#### `src/monitoring/log_loader.py`

* Carrega eventos de predição:

  * se `USE_S3_DATA=True`:

    * baixa pasta `amazon-reviews/monitoring/predictions` para `MONITORING_PREDICTIONS_PATH`,
  * percorre arquivos `date=*/prediction_*.json`,
  * converte para `DataFrame` com colunas:

    * `timestamp`, `full_text`, `predicted_label`, `confidence`, etc.
* Aplica filtro de janela de tempo (`MONITORING_LOOKBACK_DAYS`).
* Retorna DataFrame com eventos recentes (ou vazio).

---

### Geração de referência (baseline)

#### `src/monitoring/generate_reference_predictions.py`

* Garante que os dados de teste estejam disponíveis:

  * lê `DATASET_PROCESSED_TEST_PATH` ou gera a partir de `DATASET_RAW_TEST_PARQUET` utilizando `preprocess_df`.
* Carrega o modelo (local ou via MLflow, similar à API).
* Gera predições no conjunto de teste:

  * cria DataFrame de referência com:

    * `polarity`, `full_text`, `predicted_label`, `confidence`.
* Salva referência em:

  * `REFERENCE_PREDICTIONS_PATH` (Parquet),
  * opcionalmente envia para S3 (`S3_DATA_KEY_MONITORING_REFERENCE`).
* Usado tanto standalone quanto dentro das DAGs.

---

### Relatórios de drift

#### `src/monitoring/generate_drift_reports.py`

* Carrega:

  * DataFrame de referência (`reference_df`) do Parquet de referência,
  * DataFrame de logs recentes (`current_df`) via `log_loader`.
* Monta um relatório Evidently:

  * `Report` com `DataDriftPreset`,
  * gera um HTML completo (`prediction_drift_report.html`) com gráficos e métricas.
* Salva:

  * localmente em `MONITORING_REPORTS_FOLDER_PATH`,
  * opcionalmente em S3 (`S3_DATA_KEY_MONITORING_REPORTS_ITEM`).
* Loga o relatório no MLflow:

  * registra como artifact de monitoramento,
  * permite histórico de drift por execução.

---

### Container de monitoring

* `docker/monitoring.Dockerfile`:

  * imagem dedicada para rodar scripts de monitoramento:

    * `generate_reference_predictions.py`,
    * `log_loader.py`,
    * `generate_drift_reports.py`.
* Infraestrutura:

  * `infra/envs/prod/monitoring`:

    * ECR para imagem,
    * IAM para acesso a S3/MLflow,
    * CloudWatch logs.

---

## ✔ Fase 6 — Deploy e IaC (Terraform + CI/CD)

### Containers

* `docker/mlflow/.Dockerfile`:

  * tracking server + UI + Postgres backend (para ambiente local).
* `docker/model.Dockerfile`:

  * imagem usada para:

    * `ingest`, `split_batches`, `preprocess_batch`, `train`, `evaluate`,
    * via `src/model/dispatcher.py`.
* `docker/api.Dockerfile`:

  * imagem da API FastAPI.
* `docker/monitoring.Dockerfile`:

  * imagem para jobs de monitoramento.
* `docker/airflow.Dockerfile`:

  * imagem para orquestração local via Airflow.

---

### Infraestrutura como código

#### `infra/bootstrap`

* Cria recursos para:

  * **S3 de state** (`s3_tfstate.tf`),
  * **DynamoDB** para lock do Terraform (`dynamodb_tf_lock.tf`),
  * **OIDC GitHub** (`iam_github_oidc.tf`),
  * roles específicas para:

    * `oc_infra_role` (deploy de infra),
    * outras contas/roles de execução.
* Contém script `run_bootstrap.sh` para aplicar o bootstrap inicial.

#### `infra/modules`

* Módulos reutilizáveis:

  * `vpc` – VPC, subnets, routing,
  * `ecs-cluster` – cluster Fargate,
  * `ecs-task` – task definitions,
  * `ecs-service` – services,
  * `alb` – Application Load Balancer,
  * `ecr` – repositórios ECR,
  * `logs-cloudwatch` – log groups,
  * `sg` – security groups,
  * `iam` – roles/policies,
  * `s3-bucket` – buckets S3.

#### `infra/envs/prod`

* Composição de módulos para ambiente de produção:

  * `shared` – VPC, subnets, ECS cluster,
  * `data_bucket` – bucket S3 de dados (`tutoria-mlops-challenge-prod-data-bucket`),
  * `mlflow` – tracking server (ECS + ALB + RDS + S3 artifacts),
  * `model` – ECR + IAM para imagem de treinamento/model,
  * `api` – ECR + ECS + ALB da API,
  * `monitoring` – ECR + IAM para jobs de monitoramento.
* `main.tf`/`backend.tf`/`variables.tf` coordenam a composição dos módulos.

---

### CI/CD com GitHub Actions

#### `.github/workflows`

* `01-merge-main.yml`:

  * pipeline principal para branch `main`:

    * lint com `ruff`,
    * testes (`pytest` + `coverage` com `.coveragerc`),
    * build de imagens Docker,
    * publicação em ECR,
    * Terraform plan/apply para infra relevante.
* `02-pr-main.yml`:

  * validação de PR:

    * lint,
    * testes,
    * Terraform plan (sem apply).
* `_reusable-tests.yml`, `_reusable-lint.yml`:

  * workflows reutilizáveis para padronizar execução de testes/lint.
* `_reusable-build-and-push-ecr.yml`:

  * lógica compartilhada de build/push das imagens Docker.
* `_reusable-docker-test.yml`:

  * sobe container para health-check (ex.: MLflow).
* `98-build-docker-images.yml`:

  * job isolado para build/push das imagens.
* `99-terraform-force-unlock.yml`:

  * utilitário para `terraform force-unlock` (template também em `.github/ISSUE_TEMPLATE/terraform-unlock.yml`).

Cobertura de testes alvo: **80%+** (configurada em `.coveragerc` e validada na pipeline).

---

## ✔ Fase 7 — Airflow (Orquestração do Pipeline)

Airflow roda **localmente** via Docker, mas orquestra tanto execução local quanto remota (ECS Tasks), conforme variável `LOCAL` (`airflow/dags/config.py`).

### Stack Airflow

* `airflow/docker-compose.yml`:

  * serviços:

    * `airflow-webserver`,
    * `airflow-scheduler`,
    * `airflow-init`,
    * dependências.
* `airflow/.env.sample`:

  * exemplo de configuração (conn IDs, etc.).
* `docker/airflow.Dockerfile`:

  * imagem customizada com Python + dependências do projeto (src + requirements).

---

### Configuração de DAGs

#### `airflow/dags/config.py`

* Variável `LOCAL`:

  * `true` → executa via `BashOperator` (comandos `python -m ...` dentro do container),
  * `false` → executa via `ECSOperator` chamando tarefas em Fargate.
* Configuração AWS:

  * `AWS_CONN_ID`, `AWS_ECS_CLUSTER`, `AWS_ECS_LAUNCH_TYPE`,
  * `AWS_NETWORK_CONFIGURATION` (subnets, security groups),
  * nomes das task definitions/containers:

    * `AWS_MODEL_ECS_TASK_DEFINITION`,
    * `AWS_MODEL_ECS_CONTAINER_NAME`,
    * `AWS_MONITORING_ECS_TASK_DEFINITION`,
    * `AWS_MONITORING_ECS_CONTAINER_NAME`.
* Dono padrão de DAG:

  * `DEFAULT_OWNER = "mlops-challenge"`.

#### `airflow/dags/factories/ecs_operator_factory.py`

* Fábrica para criar `ECSOperator` com:

  * cluster,
  * task definition,
  * container name,
  * rede e env vars padronizadas.

---

### DAG 1 — Data Pipeline

#### `airflow/dags/data_pipeline_dag.py`

* Orquestra pipeline inicial de dados:

  * `ingest` → `src/model/data/ingest.py`,
  * `split_batches` → `src/model/data/split_batches.py`,
  * `preprocess_batch` (para um batch específico ou todos),
  * `train`,
  * `evaluate`.
* Em modo local:

  * usa `BashOperator` chamando `python -m src.model.dispatcher <step>`.
* Em modo cloud:

  * usa `ecs_operator_factory` para rodar a mesma imagem de model em ECS.

---

### DAG 2 — Weekly Training (Retraining)

#### `airflow/dags/weekly_training_dag.py`

* Objetivo: simular retraining incremental semanal:

  * mantém uma Airflow Variable (`current_batch_index`),
  * a cada execução:

    * seleciona o próximo batch para pré-processar (`get_current_batch_index`),
    * roda `preprocess_batch` apenas nesse batch,
    * roda `train` usando **todos** os batches já processados (0..k),
    * roda `evaluate`,
    * atualiza `current_batch_index` (para a próxima semana).
* Em modo local:

  * `BashOperator` via `src.model.dispatcher`.
* Em modo cloud:

  * `ECSOperator` com task de model.

---

### DAG 3 — Monitoring Data

#### `airflow/dags/monitoring_data.py`

* Orquestra pipeline de monitoramento:

  * coleta logs de predição (S3/local) → `log_loader`,
  * gera referência de predições (se necessário) → `generate_reference_predictions`,
  * cria relatório Evidently de drift → `generate_drift_reports`,
  * registra relatório no MLflow.
* Integra-se ao container de **monitoring** (local ou ECS).

---

# 🧭 Estrutura Final do Projeto (Tree “v1”)

```text
tutoria-mlops-challenge/
├── src/                    # Código principal de ML, API, monitoramento e utilidades
│   ├── model/              # Ingestão, split em batches, pré-processamento, treino, avaliação, dispatcher
│   ├── api/                # API FastAPI de inferência e logger de monitoramento
│   ├── monitoring/         # Leitura de logs, referência e relatórios de drift (Evidently + MLflow)
│   └── shared/             # Utilidades compartilhadas (S3, resolução de modelo, enums)
├── notebooks/              # EDA e experimentação (eda_01.ipynb)
├── airflow/                # Orquestração local via docker-compose e DAGs (dados, treino, monitoramento)
├── mlflow/                 # MLflow local via docker-compose (Postgres + tracking server)
├── infra/                  # Terraform (bootstrap, módulos e envs/prod: VPC, S3, ECR, ECS, ALB, RDS, IAM, OIDC)
├── docker/                 # Dockerfiles (model, api, monitoring, airflow, mlflow) e configs auxiliares
├── tests/                  # Testes unitários/integração para shared, model, api e monitoring
├── assets/                 # Artefatos auxiliares (ex.: Projeto Final Tutorial MLE.pdf)
├── .github/                # Workflows de CI/CD (lint, testes, build/push, Terraform, utilitários)
├── Makefile                # Comandos úteis (MLflow local, build/run de imagens, testes, lint)
├── requirements-model.txt  # Dependências do módulo de model (ingest, treino, etc.)
├── requirements-api.txt    # Dependências da API de inferência
├── requirements-monitoring.txt # Dependências de monitoramento (Evidently, etc.)
├── requirements-dev.txt    # Dependências de desenvolvimento (testes, lint, ferramentas)
├── monitoring_current.csv  # Amostra de logs de predição para testes/validação de monitoramento
└── README.md               # Documentação do projeto
```

# 🎥 Apresentação em Vídeo

Como parte dos entregáveis do desafio, foi gravado um vídeo explicando a arquitetura, decisões técnicas e fluxo de ponta a ponta do projeto:

* YouTube: [https://youtu.be/htlVkOu5fjg](https://youtu.be/htlVkOu5fjg)

A apresentação usada no vídeo está disponível neste repositório em: [Slides da apresentação](assets/Slides%20Apresentação.pdf).
(O vídeo acompanha esta documentação e demonstra o pipeline em funcionamento, bem como o racional por trás das escolhas de arquitetura e MLOps.)

# 🙏 Agradecimentos

Agradeço aos tutores pelo apoio, didática e incentivo:

* Manoel Veríssimo – [verissimomanoel](https://github.com/verissimomanoel)
* Douglas Batista – [dougbatista](https://github.com/dougbatista)
* Rafael Teru
