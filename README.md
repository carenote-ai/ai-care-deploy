# ai-care-deploy

AI 돌봄 서비스의 Kubernetes 배포 설정입니다. ArgoCD가 이 저장소를 읽어 클러스터를 맞춥니다. AWS 리소스(Terraform)와 CI/CD는 [ai-care-service `infra/`](https://github.com/carenote-ai/ai-care-service/tree/main/infra)에 있고, 설계 근거는 그곳의 `SPEC-gitops.md`입니다.

**비밀값(비밀번호, 키, 토큰)은 이 저장소에 절대 넣지 않습니다.** 비밀은 Secrets Manager에 두고 ESO(ExternalSecret)로만 가져옵니다.
계정 ID, VPC ID, 인증서 ARN은 비밀이 아니어서 적습니다.

## 폴더 구조

```
root/eks/kustomization.yaml      # 루트 앱이 읽는 곳(EKS): apps/ 전체
root/kind/kustomization.yaml     # kind 시험용: AWS·ALB·RDS가 필요한 앱을 뺌
apps/<묶음>/*.yaml               # ArgoCD Application 1개 = 파일 1개. 묶음은 platform, monitoring, services
charts-values/<앱>/values.yaml   # 외부 Helm 차트 값 (차트 버전은 Application 에 고정)
manifests/                       # 차트가 아닌 우리 YAML
  namespaces/                    # 네임스페이스 6개 + LimitRange (argocd 제외)
  cluster-secret-store/          # ESO ClusterSecretStore, ArgoCD admin 비밀번호 ExternalSecret
  monitoring-base/               # Grafana 대시보드·알림 규칙, Prometheus 볼륨, Discord 웹훅 ExternalSecret
  <서비스>/                      # 서비스별 Deployment, Service, Ingress, KEDA, ExternalSecret 등
kind/cluster.yaml                # kind 클러스터 (control-plane 1 + worker 1, K8s 1.36)
```

- kustomize 는 상위 폴더의 파일을 직접 읽지 못해서, `root/*` 는 `apps/platform`, `apps/services` 폴더(각자 `kustomization.yaml`)를 가리킵니다. 앱을 추가하면 그 폴더의 `kustomization.yaml` 에 한 줄 더합니다.
- `root/kind` 는 같은 목록에서 patch 로 앱을 지웁니다.

## sync wave

| wave | 앱 |
|---|---|
| -1 | namespaces |
| 0 | cert-manager, external-secrets |
| 1 | aws-load-balancer-controller, cluster-secret-store, db-init, external-dns, keda, metrics-server, monitoring-base, nvidia-device-plugin |
| 2 | argocd-ingress, kube-prometheus-stack, alloy, loki, tempo |
| 3 | redis |
| 4 | api, fe, litellm, livekit, vllm |
| 5 | dlq-handler, mlflow, worker-emergency, worker-regular |
| 6 | ml-shadow |

- wave 는 만드는 순서만 정합니다. 루트 앱은 하위 앱이 Healthy 가 될 때까지 기다리지 않습니다. 앞 앱이 준비돼야 하는 앱은 `syncPolicy.retry` 로 기다립니다(aws-load-balancer-controller 가 cert-manager 를 기다림).
- LB Controller 웹훅 인증서는 cert-manager 가 발급합니다(`enableCertManager: true`). 차트 기본값(`genCA`)은 렌더링마다 CA 를 새로 만들어 ArgoCD 재렌더링 때 웹훅 `caBundle` 과 Secret 짝이 깨집니다(12/7, PR #3·#4).

## LimitRange 선택

`argocd` 네임스페이스는 이 저장소에서 만들지 않습니다. Terraform(Helm)이 ArgoCD와 함께 만들며, 여기서 관리하면 밤에 namespaces 앱을 지울 때 ArgoCD 자신이 지워집니다. LimitRange는 나머지 6개 네임스페이스에만 있고 기본 request cpu 50m·mem 64Mi, limit mem 256Mi 입니다(cpu limit 없음).

## 검증 (AWS 없이)

```bash
# Helm 앱마다 (차트·버전은 apps/platform/<앱>.yaml 참고)
helm template <앱> <repo/chart> --version <버전> -n platform -f charts-values/<앱>/values.yaml \
  | kubeconform -kubernetes-version 1.36.0 -strict -ignore-missing-schemas -summary

# kustomize
for d in root/eks root/kind manifests/namespaces manifests/cluster-secret-store; do
  kubectl kustomize $d | kubeconform -kubernetes-version 1.36.0 -strict -ignore-missing-schemas -summary
done

# kind
kind create cluster --config kind/cluster.yaml
```

- ArgoCD Application, ESO ClusterSecretStore·ExternalSecret 은 kubeconform 이 스키마를 몰라 건너뜁니다. 차트 CRD(`argo/argo-cd` 의 `crd-application.yaml`, ESO 차트의 CRD)로 apiVersion 을 따로 확인했습니다.
- kubeconform 은 Ingress `pathType` 오타(`Prefx`)를 잡지 못합니다(쿠버네티스 스키마가 enum 을 갖지 않음). 오타는 서버 쪽 검증(`kubectl apply --dry-run=server`)에서 걸립니다.

## 밤 삭제 순서 (ALB 찌꺼기 방지)

1. Ingress 를 가진 앱(`services`, Grafana 가 든 `kube-prometheus-stack`)을 먼저 지웁니다.
2. **ALB·대상 그룹이 사라졌는지 확인합니다.** LB Controller 가 살아 있어야 ALB 가 지워집니다.
3. 루트 앱을 지웁니다(모든 앱에 `resources-finalizer.argocd.argoproj.io` 가 있어 하위 리소스도 지워짐).
4. `terraform destroy`(ephemeral).

루트 앱을 먼저 지우면 LB Controller 가 먼저 사라져 ALB 가 남을 수 있습니다.

## 규칙

- 이미지 태그는 ai-care-service 의 `build` 워크플로가 커밋합니다. 되돌릴 때는 그 커밋을 `git revert` 합니다.
- 모니터링·알림 설정은 `manifests/monitoring-base/`(대시보드, Grafana 알림)와 `charts-values/kube-prometheus-stack/values.yaml`(Alertmanager)에 있습니다.
- 차트 버전 고정, 올릴 때만 PR. 모든 Pod 에 requests·limits.
- ServiceAccount 이름은 `SPEC-tf-ephemeral.md` 의 Pod Identity 표와 같게 씁니다.
- AWS 에 저장되는 값은 ASCII 만 씁니다. YAML 주석은 한국어.
