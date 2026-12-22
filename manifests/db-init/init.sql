-- db-init Job 이 실행하는 SQL(job.yaml). 비밀번호·키는 psql 변수(:'grafana_pw', :'app_pw', :'litellm_pw', :'mlflow_pw', :'ml_job_pw', :'grafana_ro_pw', :'ml_key')로 받음
-- 이 파일을 바꾸면 ConfigMap 이름(해시)이 바뀌어 ArgoCD 가 차이를 보고 자동 동기화 → Sync 훅 Job 이 다시 돎
SELECT 'CREATE ROLE grafana LOGIN' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'grafana')\gexec
ALTER ROLE grafana WITH LOGIN PASSWORD :'grafana_pw';
SELECT 'CREATE DATABASE grafana' WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'grafana')\gexec
REVOKE CONNECT ON DATABASE grafana FROM PUBLIC;
GRANT CONNECT, TEMPORARY ON DATABASE grafana TO grafana;
CREATE EXTENSION IF NOT EXISTS vector;
SELECT 'CREATE ROLE app LOGIN' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'app')\gexec
ALTER ROLE app WITH LOGIN PASSWORD :'app_pw';
GRANT CONNECT, TEMPORARY, CREATE ON DATABASE aicare TO app;
GRANT USAGE, CREATE ON SCHEMA public TO app;
-- ML Job 계정 ml_job(SPEC-ml-filter 4.1, 12/6 결정 3). 접속만 줌. 뷰·표 권한은 앱 마이그레이션이 GRANT 로 검(명세 07 5절)
-- 마이그레이션의 GRANT ... TO ml_job 이 실패하지 않게 마이그레이션(앱 Sync)보다 먼저 있어야 함
SELECT 'CREATE ROLE ml_job LOGIN' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'ml_job')\gexec
ALTER ROLE ml_job WITH LOGIN PASSWORD :'ml_job_pw';
GRANT CONNECT ON DATABASE aicare TO ml_job;
GRANT USAGE ON SCHEMA public TO ml_job;
-- Grafana 읽기 계정 grafana_ro(#216 ③). 섀도 판정 대시보드의 데이터소스. 접속만 줌. 뷰·표 SELECT 는 앱 마이그레이션이 GRANT 로 검(명세 07 5절)
SELECT 'CREATE ROLE grafana_ro LOGIN' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'grafana_ro')\gexec
ALTER ROLE grafana_ro WITH LOGIN PASSWORD :'grafana_ro_pw';
GRANT CONNECT ON DATABASE aicare TO grafana_ro;
GRANT USAGE ON SCHEMA public TO grafana_ro;
-- 학습용 뷰 가명 ID 키(#642). 스키마·표는 마스터 소유, app 은 읽기만(뷰가 app 권한으로 읽음). ml_job·grafana_ro 에는 주지 않음
-- 키는 Secrets Manager ai-care/ml/pseudonym-id-key(64자리 hex). 비었으면(값을 넣기 전) 넣지 않고 넘어감
CREATE SCHEMA IF NOT EXISTS ml_private;
REVOKE ALL ON SCHEMA ml_private FROM PUBLIC;
CREATE TABLE IF NOT EXISTS ml_private.pseudonym_key (
  id smallint PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  key bytea NOT NULL CHECK (octet_length(key) = 32),
  updated_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON ml_private.pseudonym_key FROM PUBLIC;
GRANT USAGE ON SCHEMA ml_private TO app;
GRANT SELECT ON ml_private.pseudonym_key TO app;
SELECT :'ml_key' ~ '^[0-9a-f]{64}$' AS ml_key_ok \gset
\if :ml_key_ok
INSERT INTO ml_private.pseudonym_key (id, key) VALUES (1, decode(:'ml_key', 'hex'))
  ON CONFLICT (id) DO UPDATE SET key = EXCLUDED.key, updated_at = now()
  WHERE ml_private.pseudonym_key.key IS DISTINCT FROM EXCLUDED.key;
\else
\echo 'ml/pseudonym-id-key 값이 없거나 형식이 달라 가명 ID 키를 넣지 않음'
\endif
SELECT 'CREATE ROLE litellm LOGIN' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'litellm')\gexec
ALTER ROLE litellm WITH LOGIN PASSWORD :'litellm_pw';
SELECT 'CREATE DATABASE litellm' WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'litellm')\gexec
REVOKE CONNECT ON DATABASE litellm FROM PUBLIC;
GRANT CONNECT, TEMPORARY ON DATABASE litellm TO litellm;
SELECT 'CREATE ROLE mlflow LOGIN' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'mlflow')\gexec
ALTER ROLE mlflow WITH LOGIN PASSWORD :'mlflow_pw';
-- MLflow 가 RDS 연결(max_connections 79)을 많이 잡아 앱이 못 붙는 일을 막음. 8개면 동시 요청 4건, 넘으면 MLflow 요청만 503
ALTER ROLE mlflow CONNECTION LIMIT 8;
SELECT 'CREATE DATABASE mlflow' WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'mlflow')\gexec
REVOKE CONNECT ON DATABASE mlflow FROM PUBLIC;
GRANT CONNECT, TEMPORARY ON DATABASE mlflow TO mlflow;
\c grafana
GRANT USAGE, CREATE ON SCHEMA public TO grafana;
\c litellm
GRANT USAGE, CREATE ON SCHEMA public TO litellm;
\c mlflow
GRANT USAGE, CREATE ON SCHEMA public TO mlflow;
