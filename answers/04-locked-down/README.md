# 04 - Locked down · answers

## Fault 1 - `api` cannot reach `db`; requests hang and time out

`db-allow-clients` allow-lists ingress from `app: api-server`. The api pods are
labelled `app: api`, so the rule matched nothing and their traffic fell through
to the namespace's default-deny.

```yaml
ingress:
  - from:
      - podSelector:
          matchLabels: {app: api-server}   # -> {app: api}
```

**Signal:** `curl http://api` hangs and returns 504 (nginx gives up after
`proxy_connect_timeout`). `kubectl -n lab04 logs -l app=api` shows
`upstream timed out (110: Operation timed out) while connecting to upstream`.
Both pods are healthy; `get endpoints db` is correctly populated. The tell is
that `worker` and `report` - which the same policy allows by their own rules -
reach `db` fine. One client blocked, others fine, means a per-source rule.

**Lesson:** this is the failure mode that makes NetworkPolicy hard. A denied
packet is **dropped, not rejected**, so the client waits instead of getting a
refusal, and *nothing anywhere logs it*. No event, no status field, no message
in `describe`. The only way to see it is to compare who can reach the target
with what the selectors actually match. `kubectl get pods --show-labels` next to
`kubectl describe netpol` is the whole technique.

Note also that the policy is not "wrong" from Kubernetes' point of view - a
`podSelector` matching zero pods is perfectly legal and generates no warning.
A typo in a selector fails silently and permissively-looking, exactly like the
Service selector in scenario 01.

## Fault 2 - `worker` cannot resolve anything

`worker-egress` restricts the worker's egress. It allows traffic to the db pods,
and allows port 53 to a namespace selected by
`kubernetes.io/metadata.name: kube-dns` - but the cluster DNS pods live in the
namespace `kube-system`. (`kube-dns` is the name of the *Service*, which is
what makes this so easy to type.) The rule matched no namespace, so DNS was
denied.

```yaml
- to:
    - namespaceSelector:
        matchLabels:
          kubernetes.io/metadata.name: kube-dns   # -> kube-system
```

**Signal:** `kubectl -n lab04 logs -l app=worker` shows
`wget: bad address 'db'` and the pod ends in CrashLoopBackOff. From inside the
pod, `nslookup db` hangs for several seconds and then fails - as opposed to
fault 3, where it fails instantly.

**Lesson:** the single most common NetworkPolicy mistake. The moment a pod is
selected by *any* egress policy it is deny-by-default for egress, and people
forget that this includes DNS. Every egress policy needs an explicit DNS
allowance:

```yaml
- to:
    - namespaceSelector:
        matchLabels: {kubernetes.io/metadata.name: kube-system}
  ports:
    - {protocol: UDP, port: 53}
    - {protocol: TCP, port: 53}
```

Both protocols matter: UDP carries almost all lookups, but resolvers fall back
to TCP for large responses, and an ingress-heavy cluster will eventually hit it.

`kubernetes.io/metadata.name` is set automatically on every namespace by the API
server, which makes it the reliable way to select one.

## Fault 3 - `report` cannot resolve `db-svc`

The report container's `TARGET` pointed at `http://db-svc/query`. The Service is
named `db`.

```yaml
- name: TARGET
  value: "http://db-svc/query"   # -> http://db/query
```

**Signal:** `kubectl -n lab04 logs -l app=report` shows
`wget: bad address 'db-svc'`, immediately, then CrashLoopBackOff. Inside the
pod, `nslookup db` succeeds and `nslookup db-svc` returns NXDOMAIN at once.

**Lesson:** the discrimination against fault 2 is the point. Both pods report
essentially the same error, and both are "DNS problems", but one is a wrong
name and the other is a blocked resolver. What separates them is *timing and
scope*: NXDOMAIN is instant and specific to one name; a blocked resolver hangs
and fails for **every** name, including ones you know exist. Testing a name you
are certain of - `nslookup kubernetes.default` - settles it in one command.

## Authoring notes

**On verification.** All three faults have been observed on an enforcing
cluster (AKS with Azure NPM). Fault 1 returned 504 after the 3s
`proxy_connect_timeout` with `upstream timed out (110: Operation timed out)` in
the api log; fault 2 produced
`;; connection timed out; no servers could be reached` for *every* name,
including `kubernetes.default`; fault 3 produced NXDOMAIN for `db-svc` only,
instantly, while `db` still resolved. `preflight.sh` exists because the cluster
this was authored on originally enforced nothing at all, and the scenario
appeared solved from the first second.

**On the readiness probes.** `worker` and `report` touch `/tmp/healthy` after a
successful fetch and are readiness-probed on that file. Without it they are
"ready" the moment their container starts, including while they are looping on
a dependency they cannot reach - so a half-fixed scenario reported success. If
you write a scenario whose failure lives in a non-serving workload, give it a
readiness signal or the success check cannot see it.

**On the api's nginx config.** The api resolves its upstream through a variable
plus a `resolver` directive, with the cluster DNS address substituted into the
config at container start:

```
resolver __RESOLVER__ valid=5s ipv6=off;
set $db db.lab04.svc.cluster.local;
proxy_pass http://$db:80/query;
```

This is not decoration. With a literal hostname in `proxy_pass`, nginx resolves
it **once, at startup, and caches the address forever**. Because `lab reset`
deletes and recreates the namespace, the Service gets a new ClusterIP while
CoreDNS may still be serving the old one from cache - so nginx would latch onto
a dead address and every request would hang, a fault nobody planted. The
variable form defers resolution to request time and honours the `valid=` TTL.

The same trap, in its other form, is documented in scenario 02's answers. If you
run nginx in front of a Kubernetes Service, assume you need `resolver` plus a
variable.
