# 04 - Locked down

**Difficulty 4 · 3 planted faults · namespace `lab04`**

## Requires a cluster that enforces NetworkPolicy

A NetworkPolicy is only enforced if your CNI implements it. Without such a CNI
the API server accepts every policy and enforces none of them - so two of this
scenario's three faults would produce no symptom at all, and the lab would be
unsolvable in a very confusing way.

`preflight.sh` proves enforcement empirically (it applies a deny-all policy and
checks that a request is actually blocked). `bin/lab start 04` runs it and
refuses to deploy if the cluster does not enforce. Run it directly if you are
deploying by hand:

```bash
scenarios/04-locked-down/preflight.sh
```

That "policies are silently ignored" behaviour is not an artifact of this lab -
it is one of the most common real NetworkPolicy incidents there is. A team
writes a default-deny, believes the namespace is locked down, and nothing is
enforcing any of it.

## The app

- `db` - an HTTP stub standing in for a database, serving `/query`. Listens on
  8080, fronted by Service `db` on port 80.
- `api` - nginx, proxies `/` to `db` and returns its answer. Fronted by
  Service `api`. This is what the success check curls.
- `worker` - polls `db` in a loop; exits non-zero if it cannot reach it.
- `report` - fetches from `db` once at startup; exits non-zero if it cannot.

Four NetworkPolicies lock the namespace down: a default-deny for ingress, an
allow-all for `api` (it is the public entry point), an allow-listed ingress for
`db`, and an egress policy for `worker`.

## Goal

`bin/lab check 04` prints `db-ok`, and all 4 pods are Running/Ready.

## Rules

Three single-field errors, all inside the namespace, all independent. Two of
them are in NetworkPolicy objects and one is not.

## What makes this harder than 03

Every fault in labs 01-03 was inside the component that failed. Here, two are
not: the pod is healthy, its config is correct, and the thing breaking it is a
policy object that names it only through a label selector. Nothing in
`describe pod`, `logs`, or `get events` will mention a NetworkPolicy - Kubernetes
does not report "this connection was denied by policy X" anywhere. Dropped
packets are silent by design.

You also get three components failing to reach the same dependency in three
different ways. Telling those apart from the evidence is the exercise:

| what you see | what it means |
|---|---|
| connection refused, instantly | something answered "no" - no endpoints, or nothing listening |
| hangs, then times out | packets are being dropped in flight - policy, or a port nothing routes |
| "bad address" / NXDOMAIN | name resolution, not connectivity |

The last two can both come from a policy, which is the trap.

## Hints (only if stuck)

<details><summary>Getting oriented</summary>

`kubectl -n lab04 get networkpolicy` and then `describe` each one. Read them as:
"which pods does `podSelector` select, and for those pods, which traffic is
allowed?" Remember the rule that catches everyone: **a pod selected by any
policy for a direction is deny-by-default in that direction**, and the allowed
set is the union of every matching policy's rules.
</details>

<details><summary>A request that hangs instead of failing</summary>

Refused is a decision; a hang is silence. Compare `curl -m 5` against the
Service versus straight at the pod IP, and from more than one source pod - a
policy usually allows some sources and not others, so "who can reach it" is the
signal. Cross-check every `podSelector` in the policy against the labels the
pods actually carry: `kubectl -n lab04 get pods --show-labels`.
</details>

<details><summary>A pod that cannot resolve a name</summary>

Two very different causes look almost identical. Get inside the pod and ask DNS
directly:

```bash
kubectl -n lab04 exec deploy/<name> -- nslookup db
```

An instant NXDOMAIN means the name is wrong. A lookup that hangs and then fails
means the pod cannot reach the DNS server at all - which, in a namespace with
egress policies, is a policy problem. An egress policy must explicitly allow
UDP and TCP port 53 to the cluster DNS, and that allowance is matched by
namespace label, which is easy to get subtly wrong.
</details>
