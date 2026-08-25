#!/usr/bin/env bash
# This scenario's faults are NetworkPolicy faults. A NetworkPolicy is only
# enforced if the cluster runs a CNI that implements it (Calico, Cilium, Azure
# NPM, ...). Without one, the API server accepts every policy and silently
# enforces nothing - so the lab would look solved from the first second.
#
# This proves enforcement empirically rather than guessing from which pods run
# in kube-system. Exits non-zero if policies are not enforced.
set -euo pipefail

NS=netpol-preflight
cleanup() { kubectl delete ns "$NS" --wait=false >/dev/null 2>&1 || true; }
trap cleanup EXIT

echo "preflight: checking that this cluster enforces NetworkPolicy..."
kubectl delete ns "$NS" --wait=true >/dev/null 2>&1 || true
kubectl create ns "$NS" >/dev/null
kubectl -n "$NS" run target --image=nginx:1.27-alpine --labels=app=target --port=80 >/dev/null
kubectl -n "$NS" wait --for=condition=Ready pod/target --timeout=120s >/dev/null

kubectl apply -f - >/dev/null <<EOF
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: deny-all, namespace: $NS}
spec:
  podSelector: {}
  policyTypes: [Ingress]
EOF

ip="$(kubectl -n "$NS" get pod target -o jsonpath='{.status.podIP}')"
# kubectl run can echo the container's output twice when it falls back from
# attach to log streaming, so match on content rather than equality.
code="$(kubectl run probe -n "$NS" --rm -i --restart=Never --quiet \
  --image=curlimages/curl -- curl -s -m 6 -o /dev/null -w '%{http_code}' "http://$ip" 2>/dev/null | tr -dc '0-9' || true)"

# Fail closed: only a request that was actually blocked proves enforcement.
if [[ "$code" == *200* || -z "$code" ]]; then
  cat >&2 <<'MSG'

preflight FAILED: could not confirm that this cluster enforces NetworkPolicy.

A deny-all ingress policy was applied and the pod still answered on port 80
(or the probe produced no result at all).
Every policy in this scenario would be inert, so two of its three faults could
not produce any symptom.

You need a cluster whose CNI implements NetworkPolicy:
  kind      kind create cluster --config - <<< 'kind: Cluster
                                                networking: {disableDefaultCNI: true}'
            then install Calico or Cilium
  minikube  minikube start --cni=calico
  AKS       must be set at creation, or via `az aks update --network-policy azure`
            (also available: calico, cilium) - node pools restart
  EKS/GKE   GKE: --enable-network-policy; EKS: install the VPC CNI policy agent
            or Calico

The other scenarios in this repo do not need policy enforcement.
MSG
  exit 1
fi

echo "preflight: OK - deny-all blocked the request (curl returned '${code:-<nothing>}')."
