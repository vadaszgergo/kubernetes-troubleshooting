# 02 - Shop, two-tier · answers

## Fault 1 - `cache` pod Pending

The memory request and limit say `64Gi` where `64Mi` was meant - a units typo,
one character wrong. No node in a small cluster has 64 GiB of allocatable
memory, so the scheduler can never place the pod.

```yaml
resources:
  requests: {cpu: 100m, memory: 64Gi}   # -> 64Mi
  limits:   {cpu: 200m, memory: 64Gi}   # -> 64Mi
```

**Signal:** `describe pod` -> `FailedScheduling ... Insufficient memory`. Note
that `get pods` shows `Pending` with no restarts and no logs: the container was
never created, so there is nothing to have logged anything. Compare the request
against what the node actually offers:

```bash
kubectl describe node | grep -A6 "Allocated resources"
```

**Lesson:** requests are a *reservation*, not a measurement. The scheduler
subtracts them from a node's allocatable capacity for the pod's entire lifetime,
whether or not a single byte is touched. It is a promise the cluster makes on
the pod's behalf, and it must fit on one node - requests are never spread across
several.

This redis idles at about 3Mi, so `64Mi` is already generous. The interesting
version of this mistake is not the one you see here: a request of `1Gi` would
have scheduled fine and then quietly held a quarter of a small node hostage
forever, and the first sign of trouble would be some *other* pod going Pending
on a node that is 95% idle. An impossible request fails loudly and gets fixed in
minutes; a merely wasteful one survives for months. Size requests from observed
usage (`kubectl top pod`) plus headroom.

Note also that the units are binary: `Mi`/`Gi` are mebibytes and gibibytes,
while `M`/`G` are decimal megabytes and gigabytes. `64M` and `64Mi` are not the
same number, and a bare `64` means 64 *bytes*.

## Fault 2 - `frontend` pods Running but 0/1, no endpoints

Readiness probe pointed at `/health`; the nginx config only serves `/healthz`
(everything else returns 404).

```yaml
readinessProbe:
  httpGet: {path: /health, port: 80}   # -> /healthz
```

**Signal:** `describe pod` →
`Readiness probe failed: HTTP probe failed with statuscode: 404`.

**Lesson:** same outward symptom as fault 2 of scenario 01 - empty endpoints -
but the opposite cause. Here the selector matches fine; the pods are simply never
Ready. `get pods` distinguishes them instantly: `0/1 Running` means a probe
problem, `1/1 Running` with empty endpoints means a selector problem.

## Fault 3 - `backend` reports perfect health and serves nothing

Service `backend` had `targetPort: 80`, but the container listens on 8080
(`containerPort: 8080`, and the mounted nginx conf says `listen 8080`).

```yaml
ports:
  - port: 80
    targetPort: 80   # -> 8080
```

**Signal:** the endpoints line - `10.244.0.28:80` - contradicts the pod's
`containerPort: 8080`. Everything else looks green: Deployment available, pod
`1/1 Ready` (its own probe correctly targets 8080), Service has a ClusterIP and
endpoints. Traffic to the Service is refused, so the frontend's `proxy_pass`
returns 502.

**Lesson:** `containerPort` is documentation - nothing validates it against the
Service and nothing checks that a process is bound. Endpoints are generated from
`targetPort`, so they will happily advertise a port nothing listens on. Read the
port in the endpoints output, don't just count the addresses. To split "workload
broken" from "routing broken", curl the pod IP directly and bypass the Service.

## A note on what did not work

While this scenario was being built, the frontend's config said
`proxy_pass http://backend:8080/api` - the *pod's* port rather than the
*Service's*. Service `backend` exposes port 80 (forwarding to 8080), so nginx
dialled a port the Service does not have, and the packets went nowhere: no
`connection refused`, just a hang until `proxy_connect_timeout` (default 60s)
and then a 504.

It went unnoticed because it did not fail at first. The config had been changed
in the ConfigMap while the frontend pods were already running, and **editing a
ConfigMap does not restart anything**. The mounted file updates within about a
minute, but nginx only reads its config at start or on reload, so the pods kept
serving from the old, working config. The bug only appeared later, on a fresh
deploy where nginx loaded the new config from the start.

Two lessons, both general:

- `proxy_pass` at a Service must use the Service's `port`, not the container's
  `targetPort`. Getting it wrong hangs rather than refuses, because traffic to
  an undefined port on a ClusterIP is silently dropped.
- A ConfigMap change is invisible to a running process. If the consumer does not
  watch its config file, you need `kubectl rollout restart deploy/<name>` - and
  a config that is only wrong after a restart is a config that will break at the
  worst possible time, such as a node drain at 3am.
