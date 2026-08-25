# Fault catalogue

Classes of deliberate fault, the symptom they produce, and where they have been
used. Keep this current when adding scenarios - the point is that later labs
combine *unused* classes, and reuse an old one only when the symptom now has a
different cause.

## Used so far

| Class | Symptom | Diagnostic that nails it | Used in |
|---|---|---|---|
| `config-object-name` | pod stuck `ContainerCreating` | `describe pod` events: FailedMount | 01 |
| `service-selector` | pods `1/1`, endpoints empty | `get endpoints` | 01 |
| `scheduling-resources` | pod `Pending` | `describe pod`: FailedScheduling / Insufficient X | 02 |

Note for `scheduling-resources`: the request must be impossible on *any* node
(e.g. `64Gi`), not merely too big for the node you happen to run. Requires
autoscaling to be off.
| `probe-path` | pods `0/1 Running`, endpoints empty | `describe pod`: probe statuscode | 02 |
| `service-targetport` | everything green, connection refused | endpoints port vs containerPort | 02 |
| `initcontainer-loop` | pod stuck `Init:0/1` | `logs <pod> -c <init>` | 03 |
| `command-crash` | `CrashLoopBackOff`, exit 1 | `logs <pod>` (or `--previous`) | 03 |
| `oom-limit` | `CrashLoopBackOff`, exit 137 | `describe pod`: Last State / OOMKilled | 03 |
| `networkpolicy-deny` | connection hangs, never refused | compare policy selectors vs `pods --show-labels` | 04 |
| `networkpolicy-dns-egress` | every lookup fails, slowly | `nslookup` inside the pod; egress rules for port 53 | 04 |
| `dns-wrong-name` | NXDOMAIN, instantly | `nslookup <name>` inside the pod | 04 |

## Not yet used - candidates for future scenarios

| Class | Symptom |
|---|---|
| `image-tag` | `ImagePullBackOff` / `ErrImagePull` |
| `image-registry-auth` | `ImagePullBackOff` with 401, needs an imagePullSecret |
| `liveness-too-aggressive` | endless restarts of a healthy app (slow start, no startupProbe) |
| `secret-key-name` | container starts but app misbehaves; wrong env var value |
| `rbac-serviceaccount` | app 403s against the API server |
| `pvc-pending` | pod Pending on an unbound PVC / missing StorageClass |
| `node-selector-taint` | Pending: no node matches nodeSelector, or taint not tolerated |
| `hostport-conflict` | second replica Pending forever |
| `readiness-vs-liveness` | rolling update never completes, `maxUnavailable` stalls |
| `label-drift-2-deployments` | Service fronts pods from two Deployments; half the requests fail |

Note that 04 needs a CNI that enforces NetworkPolicy; see its `preflight.sh`.
Any future policy-based fault inherits that requirement.

That last one is the honest end-state: intermittent failure. Every fault above
is deterministic - the app is either up or down. Real incidents are usually
"works 60% of the time", which needs a different diagnostic instinct.
