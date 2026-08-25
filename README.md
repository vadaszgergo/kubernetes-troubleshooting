# Kubernetes troubleshooting labs

Deliberately broken Kubernetes applications for practice. Each scenario deploys
a small app with a known number of planted faults; you get the fault *count* and
a success criterion, never the location.

Everything is sized for a small single-node cluster (2 vCPU / 4 GiB is plenty) -
minikube, kind, k3s, or a one-node managed cluster all work.

**Turn cluster autoscaling off.** Some scenarios plant faults that make a pod
unschedulable. An autoscaler responds to an unschedulable pod by adding a node,
so after a few minutes the symptom disappears on its own - and you get billed
for a node you did not want. A fixed-size cluster is a prerequisite, not a
preference.

## Layout

```
scenarios/<id>/manifest.yaml   the broken app - this is what you deploy
scenarios/<id>/README.md       brief: what it should do, goal, collapsible hints
scenarios/<id>/meta.env        namespace, fault count, success test
answers/<id>/README.md         each fault, its signal, and the lesson
answers/<id>/solution.yaml     known-good manifest (diff it against the broken one)
scenarios/_template/           copy this to add a scenario
bin/lab                        runner
```

## Usage

Each scenario is a single manifest. Nothing here needs the helper script - this
is the whole workflow:

```bash
kubectl apply -f scenarios/03-reports-pipeline/manifest.yaml   # deploy it broken
kubectl -n lab03 get pods                                    # look at it
# ...diagnose, edit the manifest, re-apply...
kubectl run check -n lab03 --rm -it --restart=Never \
  --image=curlimages/curl -- curl -s http://api                # success test
kubectl delete ns lab03                                      # clean up
```

The namespace, the URL to curl and the string that proves success are in each
scenario's `meta.env`.

Fix the YAML and re-apply rather than patching live objects - the file should
stay the source of truth, which is also what you would do in a real repo.

### bin/lab (optional)

`bin/lab` is a ~70-line bash wrapper around exactly those commands, so you don't
have to retype namespaces and URLs. It is convenience, not magic - read it, or
ignore it entirely.

```bash
bin/lab list          # table of scenarios: id, difficulty, fault count
bin/lab start 03      # kubectl apply of that scenario's manifest.yaml
bin/lab status 03     # pods + services + endpoints + recent Warning events
bin/lab check 03      # curls CHECK_URL from a throwaway pod, prints PASS/FAIL
bin/lab reset 03      # delete the namespace and redeploy it broken
bin/lab solve 03      # apply answers/<id>/solution.yaml - spoils the scenario
bin/lab stop 03       # delete the namespace
```

Scenario ids match on prefix, so `03` is enough.

**It does not touch your kubeconfig.** It runs against whatever context
`kubectl` is already using, exactly as if you typed the commands yourself. Point
it somewhere first if that is not what you want:

```bash
export KUBECONFIG=/path/to/your.kubeconfig    # or:
kubectl config use-context my-sandbox
```

`start` prints the context it is about to deploy into, and `stop` / `reset` ask
for confirmation before deleting a namespace - set `LAB_ASSUME_YES=1` to skip
the prompt in scripts.

## Scenarios

| id | namespace | diff | faults | app |
|---|---|---|---|---|
| 01-broken-web | `lab01` | 1 | 2 | one Deployment behind a ClusterIP Service |
| 02-shop-two-tier | `lab02` | 2 | 3 | frontend proxying to a backend, plus a cache |
| 03-reports-pipeline | `lab03` | 3 | 3 | api with an init container, worker, cache, db |
| 04-locked-down | `lab04` | 4 | 3 | api, worker, report and db behind NetworkPolicies |

Each scenario owns a namespace named after its number, so labs never collide and
cleanup is always `kubectl delete ns labNN`.

Scenario 04 needs a cluster whose CNI enforces NetworkPolicy (kind or minikube
with Calico/Cilium, GKE with `--enable-network-policy`, AKS created with
`--network-policy`). It ships a `preflight.sh` that proves enforcement before
deploying, and `bin/lab start` refuses to run the scenario without it. Labs
01-03 run on any cluster.

## Adding a scenario

1. `cp -r scenarios/_template scenarios/04-your-name`, fill in `meta.env`
   (namespace `lab04`, matching the number),
   `README.md`, and write `manifest.yaml` as the **working** app first.
2. Deploy it, confirm it works, save that file as `answers/04-your-name/solution.yaml`.
3. Break it: edit only `scenarios/04-your-name/manifest.yaml`, one field per
   fault, then `diff -u` the two files - the diff should show exactly the faults
   and nothing else.
4. Deploy the broken one and confirm each fault produces the symptom you intended
   (and that no fault accidentally masks another, unless you meant it to). Do
   this on a **freshly created namespace**, not one you have been editing - see
   scenario 02's answers for what that mistake costs.
   Make each fault independent of the cluster it runs on. A resource request
   tuned to be just-too-big for one node silently becomes schedulable on a
   bigger one, and the fault quietly stops existing; prefer a value that cannot
   fit anywhere (`64Gi`) over one calibrated to your current node.
   If the scenario depends on a cluster feature that can be silently absent, add
   a `preflight.sh`; `bin/lab start` runs it and aborts on a non-zero exit.
5. Write `answers/04-your-name/README.md` and add the fault classes to
   [FAULT-CATALOG.md](FAULT-CATALOG.md).

Difficulty comes from these, roughly in order:

- **more faults**, and faults that are *independent* rather than chained
- **shared symptoms** - two faults that look identical from the outside and must
  be told apart from evidence
- **false green** - components that report themselves healthy while broken
  (fault 3 of scenario 02 is the archetype)
- **failure at a distance** - the symptom appears in a component that is itself
  configured correctly
- **intermittent failure** - works most of the time; the hardest class, and not
  yet represented here
