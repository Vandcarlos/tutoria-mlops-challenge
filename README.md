```markdown
# 📦 tutoria-mlops-challenge
[![Python](https://img.shields.io/badge/Python-3.10+-blue.svg)](https://www.python.org/)
[![MLflow](https://img.shields.io/badge/MLflow-active-orange.svg)](https://mlflow.org/)
[![AWS](https://img.shields.io/badge/AWS-ECS%20%7C%20S3%20%7C%20RDS-ff9900.svg)](https://aws.amazon.com/)
[![Terraform](https://img.shields.io/badge/Terraform-IaC-623ce4.svg)](https://www.terraform.io/)
[![CI/CD](https://img.shields.io/badge/GitHub-Actions-2088ff.svg)](https://github.com/)

Repositório oficial do **MLOps End-to-End Challenge**, contendo uma implementação completa e escalável de um pipeline de Machine Learning — **do dado bruto até o deploy em produção**, com monitoramento, retraining, esteira CI/CD e infraestrutura real em AWS.

O projeto representa a evolução estruturada do **MLOps Nível 0 → Nível 1+**, seguindo padrões usados por equipes profissionais de ML Engineering.

---

# 🚀 Visão Geral do Projeto

Este repositório implementa:

- **Ingestão** do dataset *Amazon Reviews* (KaggleHub)
- **Pré-processamento** modular e reprodutível por batches
- **Treinamento** e **avaliação** com TF-IDF + modelos lineares (sklearn)
- **MLflow Tracking + Registry** (RDS + S3)
- **API FastAPI** com deploy no **AWS ECS Fargate + ALB**
- **Monitoramento** contínuo (Evidently + logs de predição)
- **Referência de drift** para comparação entre janelas temporais
- **Terraform IaC** para todo o ambiente (VPC, ECS, ALB, RDS, S3, IAM, OIDC)
- **GitHub Actions CI/CD** (lint, testes, build/push, Terraform apply)
- **Orquestração** via Airflow (local) e ECS Tasks (AWS)

---

# 🎥 Explicação do Projeto

Um vídeo explicando toda a arquitetura, decisões técnicas e fluxo do projeto está disponível abaixo:

▶️ **YouTube**: https://youtu.be/htlVkOu5fjg

📑 **Slides utilizados na apresentação:**
[assets/Slides Apresentação.pdf](assets/Slides%20Apresentação.pdf)

O documento **DESAFIO.md** contém o passo a passo detalhado de como cada fase foi implementada.

---

# 📁 Estrutura de Pastas (atualizada)

```

tutoria-mlops-challenge/
├── src/
│   ├── api/                     # API FastAPI (predict, healthcheck, logger)
│   ├── model/                   # Ingestão, split, preprocess, treino, avaliação
│   ├── monitoring/              # Log loader, referência e relatórios Evidently
│   ├── shared/                  # S3 utils, model resolver, schemas, enums
│
├── docker/                      # Dockerfiles: model, api, monitoring, mlflow, airflow
│
├── infra/                       # Terraform (bootstrap, módulos, prod)
│
├── airflow/
│   ├── docker-compose.yml       # Execução local do Airflow
│   └── dags/                    # DAGs: data pipeline, retraining, monitoring
│
├── mlflow/                      # MLflow local (Postgres + Tracking Server)
│
├── assets/                      # Slides da apresentação, PDF do desafio e imagens
├── tests/                       # Testes unitários e integração (alta cobertura)
├── .github/
│   └── workflows/               # Lint, Testes, Build, Push, Terraform Plan/Apply
│
├── Makefile                     # Pipelines: model, api, monitoramento, build-all
├── requirements-*.txt           # Dependências por módulo (model/api/monitoring/dev)
└── README.md

```

---

# 🧠 Fluxo Completo do Sistema

## 1️⃣ **Ingestão**
- Download via `kagglehub`
- Conversão para Parquet
- Divisão em **10 batches**
- Sincronização opcional com **S3**

## 2️⃣ **Pré-processamento**
- Limpesa de nulos e campos inconsistentes
- Construção da coluna `full_text`
- Geração de parquet processado (local + S3)
- Usado por treino, avaliação e referência de drift

## 3️⃣ **Treinamento**
- Pipeline sklearn: **TF-IDF + Logistic Regression**
- Registro automático no **MLflow Registry**
- Armazenamento dos artefatos no **S3 Artifact Store**
- Métricas completas registradas

## 4️⃣ **Avaliação**
- Test set processado automaticamente
- Logs de:
  - Acurácia
  - F1
  - Matriz de confusão
- Histórico de versões no Model Registry

## 5️⃣ **Deploy**
- API FastAPI containerizada
- Publicação em:
  - **ECR** → armazena imagens
  - **ECS Fargate** → execução serverless
  - **ALB** → roteamento/healthcheck
- Pronta para Traffic Shifting / Blue-Green

## 6️⃣ **Monitoramento**
- Logs JSON de predição (`prediction_*.json`)
- Sincronização local ↔ S3
- `reference_predictions.parquet` para baseline
- Evidently:
  - `DataDriftPreset`
  - Relatórios HTML versionados
- Relatórios enviados ao MLflow como artefatos

## 7️⃣ **CI/CD**
- GitHub Actions:
  - Ruff (lint)
  - PyTest + coverage
  - Build & Push (ECR)
  - Deploy via Terraform com OIDC
- Gate de qualidade:
  - Cobertura mínima
  - Lint obrigatório

---

# 🧪 Testes

Testes abrangem:

- ingest → preprocess → train → evaluate
- API (routers, schemas, serviço de inferência)
- Monitoramento (log loader, referência, drift)
- Resolver de modelo (versão, estágio)
- Utilidades S3 (com mocks boto3)

Rodar todos:

```

make test

```

---

# 🐳 Docker / Makefile

Alguns comandos essenciais:

```

make model-pipeline        # ingest → preprocess → train → evaluate
make run-api               # sobe API local com reload
make monitoring-generate   # referência de predições
make monitoring-drift      # relatório Evidently
make build-all             # build de todas as imagens

```

---

# ☁️ Infraestrutura (Terraform)

A pasta `infra/` contém:

- **bootstrap**: OIDC + state + roles
- **modules**: vpc, ecs, rds, s3, ecr, alb, sg, iam
- **envs/prod**: ambiente completo de produção
  - MLflow tracking server (ECS + RDS)
  - API (ECS + ALB)
  - Buckets S3 (dados + artefatos)
  - Repositórios ECR

Deploy:

```

cd infra/envs/prod
terraform init
terraform apply

```

---

# 🔄 Airflow

O Airflow orquestra:

1. ingestão
2. preprocessamento
3. treinamento
4. avaliação
5. monitoramento

Execução local:

```

cd airflow
docker compose up

```

---

# 🙏 Agradecimentos

Agradeço aos tutores que acompanharam este desafio:

- **Manoel Veríssimo** – https://github.com/verissimomanoel
- **Douglas Batista** – https://github.com/dougbatista
- **Rafael Teru**

---

# 📬 Contribuição

Sinta-se à vontade para abrir **issues**, **pull requests** ou sugerir avanços para as próximas versões.

---

# 📄 Licença

Distribuído sob a licença MIT. Veja `LICENSE` para mais detalhes.
```
