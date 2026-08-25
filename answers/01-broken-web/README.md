# 01 - Broken web · answers

## Fault 1 - pods stuck in ContainerCreating

The Deployment's volume references ConfigMap `web-content-cm`; the ConfigMap is
named `web-content`.

```yaml
volumes:
  - name: content
    configMap:
      name: web-content-cm   # -> web-content
```

**Signal:** `kubectl describe pod` / `get events` →
`MountVolume.SetUp failed for volume "content" : configmap "web-content-cm" not found`.

**Lesson:** the kubelet cannot start a container until every volume is mounted,
and a missing ConfigMap or Secret is not an error on the *object* - the
Deployment stays "available: 0" with no complaint of its own. The reason only
exists at pod level, in Events.

## Fault 2 - pods Ready, Service serves nothing

Service selector was `app: web-frontend`; the pods are labelled `app: web`.

```yaml
spec:
  selector:
    app: web-frontend   # -> web
```

**Signal:** `kubectl get endpoints web` → `<none>`, while pods are `1/1 Running`.

**Lesson:** a Service is a label query, nothing more. It has no idea whether the
query matched anything, so a typo produces zero errors anywhere - just silence
on the wire. Empty endpoints has exactly two causes: the selector matches no
pods, or the matched pods are not Ready. Scenario 02 uses the second one.
