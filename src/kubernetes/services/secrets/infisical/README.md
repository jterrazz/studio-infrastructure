# Infisical operator

Brings each unit's secrets from the vault into the cluster, and keeps them up to date. A
password reaches a program without passing through git, a settings file or a deploy.

[Infisical](https://infisical.com) is a cloud service, and the vault. Only its
[operator](https://infisical.com/docs/integrations/platforms/kubernetes/overview) runs here,
the small program that reads it. It has no page to open.

## Why it is here

An application's CI must be able to deploy without ever seeing a secret. So a manifest lists
only the names of the keys it needs. The operator fetches the values, from inside the cluster.

## How it works

```text
 manifest.yaml    names the keys
        │ the chart
 InfisicalSecret  says which folder
        │ the operator
 Infisical        read every 5 minutes
        │
 Secret <unit>-secrets
        │ when the pod starts
 The unit's pods
```

- **Nobody writes the folder.** It comes from the unit's place in the repository: `/services/…` for
  a tool, `/applications/…` for an application
  ([ADR-036](../../../../../docs/decisions/036-the-infisical-tree-mirrors-the-repository.md)).
- **A changed value restarts the programs that read it**, when our chart runs them. A tool
  installed from its own chart keeps the old value until someone restarts it.
- **A unit that pulls from our registry gets a second Secret**, `registry-credentials`. Its values
  come from a separate project, `studio-ci`.

[Security](../../../../../docs/concepts/security.md#secrets) follows a secret from end to end. What
the founder sets in the vault is in
[Outside the repository](../../../../../docs/reference/outside.md#infisical).

## Its limits

- **An application cannot ask for another's folder.** Admission refuses any other folder,
  environment or shape.
- **It cannot serve what is installed before it.** The deploy reads those few secrets itself
  ([ADR-015](../../../../../docs/decisions/015-deploy-secrets-are-fetched-once-by-ansible.md)).
- **It never writes to Infisical.** The founder alone sets the values.
- **Its own identity is broader than one unit.** The vault's plan cannot limit it to a folder
  ([what the gates do not cover](../../../../../docs/concepts/security.md#what-the-gates-do-not-cover)).

## What can go wrong

- **A Secret deleted by hand does not come back.** The operator writes only when the value changes in
  Infisical or its object is touched
  ([how to bring it back](../../../../../docs/guides/rotate-a-credential.md#a-deleted-managed-secret-does-not-come-back)).
- **A missing folder makes no noise.** One was gone for two days before the daily tests saw it. The
  alert below exists for that.
- **Infisical is unreachable.** What runs keeps running on the values it has. Do not rotate or
  rebuild until the vault is back
  ([Emergency access](../../../../../docs/guides/emergency-access.md)).

## What was rejected

- **Secrets in the deploy command, or encrypted in git.** Every deployer would hold every value, and
  each rotation would be a commit.
- **Merging `studio-ci` into the main project.** GitHub signs in to it. A project apart is the
  clearest limit to what GitHub can read.
- **The chart's default names.** They are cut at 15 characters, which gave `infisical-secre-*`.
  `fullnameOverride: infisical` keeps them readable.

The `InfisicalSecret` schema is copied into this repository for the tests. Refresh it with the operator
([Pairs to keep equal](../../../../../docs/reference/outside.md#pairs-to-keep-equal)).

## Alerts

There is one rule. A stopped operator raises `host-deployment-unavailable`, and a
pod without its Secret fails its own unit's check.

### infisical-secret-not-synced

Why: a unit's secrets have not synced for thirty minutes. It runs on old values, and may not start after its next restart.

Respond: run `kubectl describe infisicalsecret` on the object named and read its
conditions. Then check in Infisical that the folder and the environment exist, and
that the identity may read them. Recovered when the object is ready and the Secret
holds the expected key names. Never print the values.

A deleted object escapes this rule. Compare the list with panel 42 of
**Host > Cluster**.
