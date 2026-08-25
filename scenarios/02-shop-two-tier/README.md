# 02 - Shop, two-tier

**Difficulty 2 · 3 planted faults · namespace `lab02`**

## The app

`frontend` (2× nginx) reverse-proxies `/` to the `backend` Service, which
answers `backend-ok`. A `cache` (redis) is deployed alongside; nothing calls it
yet, but it is expected to run.

## Goal

`bin/lab check 02` prints `backend-ok`, and all 4 pods are Running/Ready.

## Rules

Three single-field errors in `manifest.yaml`, all inside the namespace. They are
**independent** - fixing one will not reveal another, so triage in any order.

## What makes this harder than 01

- Two different faults produce the *same* outward symptom (a Service that
  answers nothing). Telling them apart is the exercise.
- One component reports itself completely healthy - Deployment available, pod
  `1/1 Ready`, Service endpoints populated - and still cannot serve a request.

## Hints (only if stuck)

<details><summary>Pending pod</summary>

`Pending` means no node was chosen. `describe pod` gives the scheduler's reason
verbatim under Events - it names the resource that did not fit.
</details>

<details><summary>Pods Running but 0/1</summary>

Running is about the container process; Ready is about the probe. `describe pod`
prints the probe's actual HTTP status code. Compare the probe path against the
paths the container is configured to serve.
</details>

<details><summary>The component that looks healthy</summary>

Endpoints are built from the Service's `targetPort` - Kubernetes never checks
that anything is listening there. Read the port in the endpoints line and
compare it with the port the container actually binds. Proving it: curl the pod
IP directly, bypassing the Service.
</details>
