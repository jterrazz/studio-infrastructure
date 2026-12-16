# External pairs

The chart packages `files/names.yaml`. Four facts still cross an administrative boundary.

| Fact | Other owner | Verification |
| --- | --- | --- |
| Public key for ci-deploy | GitHub secret `CI_DEPLOY_SSH_PRIVATE` | Deploy connects over SSH with that key. |
| Registry push accounts in zot | Infisical project studio-ci | The image job logs in and publishes by digest. |
| GitHub owner ID in `names.yaml` | GitHub account | Compare with `gh api users/jterrazz --jq .id` before changing the issuer policy. |
| Helm in `versions.yaml` | studio-actions | The chart test packages the pinned tag and checks the published digest. |
