-- db-init Job 이 실행하는 SQL(job.yaml). 비밀번호는 psql 변수(:'grafana_pw', :'app_pw', :'litellm_pw')로 받음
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
SELECT 'CREATE ROLE litellm LOGIN' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'litellm')\gexec
ALTER ROLE litellm WITH LOGIN PASSWORD :'litellm_pw';
SELECT 'CREATE DATABASE litellm' WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'litellm')\gexec
REVOKE CONNECT ON DATABASE litellm FROM PUBLIC;
GRANT CONNECT, TEMPORARY ON DATABASE litellm TO litellm;
\c grafana
GRANT USAGE, CREATE ON SCHEMA public TO grafana;
\c litellm
GRANT USAGE, CREATE ON SCHEMA public TO litellm;
