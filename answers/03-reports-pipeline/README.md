# 03 - Reports pipeline · answers

## Fault 1 - `api` stuck in `Init:0/1` forever

The init container polls the db with `nc -z $DB_HOST $DB_PORT`, and `DB_PORT`
was `6739` - a transposition of `6379`, the port Service `db` actually exposes.

```yaml
- name: DB_PORT
  value: "6739"   # -> 6379
```

**Signal:** `kubectl logs <api-pod> -c wait-for-db` →
`waiting for db:6739`, repeating forever. `kubectl get svc db` shows 6379.

**Lesson:** the pod's main containers do not exist yet, so `kubectl logs <pod>`
with no `-c` will not help you and neither will `get pods` beyond the count in
`Init:0/1`. An init container that never succeeds is an infinite, silent block -
this is the failure mode of every "wait for my dependency" pattern, and it is
why such loops should log what they are waiting for on every attempt.

A detail worth keeping: the original version of this lab used `nc -z` with no
`-w` timeout. Against a ClusterIP with no matching service port, the connection
never refuses and never times out, so the loop blocked on its *first* attempt
and printed nothing at all. Always give a network wait loop a timeout, or you
will be debugging it with no output whatsoever.

## Fault 2 - `worker` in CrashLoopBackOff, exit 1

`QUERY_FILE` pointed at `/etc/reports/query.sql`; the ConfigMap key - and
therefore the filename projected into the volume - is `queries.sql`.

```yaml
- name: QUERY_FILE
  value: "/etc/reports/query.sql"   # -> /etc/reports/queries.sql
```

**Signal:** `kubectl logs <worker-pod>` →
`FATAL: cannot open /etc/reports/query.sql`. Cross-check the real filename with
`kubectl get cm worker-queries -o jsonpath='{.data}'` or by `exec`-ing into any
running pod that mounts it.

**Lesson:** the container's own logs are the answer here, and they are the
*only* place the answer exists - nothing in `get pods`, `describe`, or events
knows why the process chose to exit 1. Note the contrast with fault 1 of
scenario 01: a ConfigMap that does not exist stops the pod from ever starting,
with a loud kubelet event. A ConfigMap that exists but whose *keys* you read
wrongly lets the pod start and fail on its own terms, with no event at all.

## Fault 3 - `cache` in CrashLoopBackOff, reason OOMKilled, exit 137

The container allocates `FILL_MB` of memory at startup. It was set to 400 while
the container's memory limit is 128Mi.

```yaml
- name: FILL_MB
  value: "400"    # -> 32
```

**Signal:** `kubectl describe pod <cache-pod>` →
`Last State: Terminated, Reason: OOMKilled, Exit Code: 137`. The logs show
`warming cache with 400MB` and then stop mid-sentence - the process was killed
by the kernel and never got to report anything.

**Lesson:** exit 137 is 128+9, i.e. SIGKILL. The kernel's cgroup OOM killer
enforces `limits.memory` and gives the process no chance to log, catch a signal
or clean up. That is why this fault looks identical to fault 2 in `get pods`
(both CrashLoopBackOff) but is invisible in logs - it is the one case where
`describe` beats `logs`, because the evidence is recorded *about* the container
rather than *by* it.

Either side of the mismatch is a legitimate fix, and choosing is the real
judgement call: lower the app's appetite (`FILL_MB` → 32) if 400MB was a
misconfiguration, or raise `limits.memory` if the workload genuinely needs it -
paying for that memory on every node it ever schedules to. The canonical
solution here lowers `FILL_MB`, on the assumption the app was wrong. `lab check`
passes either way.

## A note on what did not work

An earlier version of this cache used a `medium: Memory` emptyDir at `/dev/shm`
and filled it with `dd`. Memory-backed emptyDir pages are charged to the pod's
cgroup, so the first run did OOM correctly - but the tmpfs is a *pod*-level
volume that survives container restarts, so the restarted container had to
initialise inside a cgroup its own predecessor had already filled. The result
was `RunContainerError` / `StartError` from runc rather than a clean
`OOMKilled`, which teaches the wrong lesson. Worth knowing if you ever see
`procReady not received` on a pod with a memory-backed volume.
