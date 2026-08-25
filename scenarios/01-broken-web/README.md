# 01 - Broken web

**Difficulty 1 · 2 planted faults · namespace `lab01`**

## The app

One `Deployment` (2× nginx) serving a static page from a `ConfigMap`, with a
`ClusterIP` Service in front of it.

## Goal

`bin/lab check 01` prints `OK - you fixed it`, and both pods are Running/Ready.

## Rules

Both faults are single-field errors in `manifest.yaml`. Nothing is wrong with
the images, the node, or anything outside the namespace. Fix the YAML and
re-apply rather than patching live objects - you want the file to be the truth.

## Hints (only if stuck)

<details><summary>Where to look first</summary>

A pod that never leaves `ContainerCreating` has not had its volumes set up.
`kubectl -n lab01 describe pod <name>` and read the Events at the bottom.
</details>

<details><summary>The second fault</summary>

The pods can be perfectly healthy and the Service still serve nothing. A Service
is just a label query - ask it what it actually matched:
`kubectl -n lab01 get endpoints web`.
</details>
