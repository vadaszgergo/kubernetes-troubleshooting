# 03 - Reports pipeline

**Difficulty 3 · 3 planted faults · namespace `lab03`**

## The app

Four components:

- `db` - redis, fronted by Service `db`
- `api` - nginx serving the report endpoint, fronted by Service `api`. It has an
  **init container** that blocks until the db is reachable, so the API never
  starts up against a missing database.
- `worker` - reads its query set from a ConfigMap at startup, then idles
- `cache` - warms an in-memory buffer at startup, then idles

## Goal

`bin/lab check 03` prints `reports-api-ok`, and all 4 pods are Running/Ready.

## Rules

Three single-field errors in `manifest.yaml`, all inside the namespace. They are
independent - fixing one will not reveal another.

## What makes this harder than 02

Nothing here is a networking problem. All three faults are **pod lifecycle**
faults, and two of them land in the same `kubectl get pods` state despite having
completely unrelated causes and completely different fixes. `get pods` will not
separate them for you; you need the per-container detail.

For one of the three, the container's own logs tell you the answer outright. For
another, the logs are useless by design - the process is killed from outside and
never gets to explain itself, so the evidence only exists in the pod's status.
Knowing which tool answers which question is the whole exercise.

## Hints (only if stuck)

<details><summary>A pod stuck in Init:0/1</summary>

The main containers have not started at all - an init container is still
running, and the pod waits for it to exit 0. Init containers have their own
logs, which `kubectl logs <pod>` will not show you by default:
`kubectl -n lab03 logs <pod> -c <init-container-name>`. `describe pod` lists
the init container's name, command and environment.
</details>

<details><summary>A pod restarting with STATUS Error / CrashLoopBackOff</summary>

The process started and exited non-zero. `kubectl -n lab03 logs <pod>` returns
the last run's output even while the pod sits in backoff. If the container has
already been cleaned up, `--previous` asks for the prior instance explicitly.
</details>

<details><summary>A pod restarting but the logs explain nothing</summary>

When a container is killed by something outside itself, the reason is recorded
in the pod's status rather than its output:
`kubectl -n lab03 describe pod <name>`, then read **Last State: Terminated**
and the `Reason` / `Exit Code` next to it. Exit 137 = killed by SIGKILL.
Compare what the container tries to allocate against what it is allowed to.
</details>
