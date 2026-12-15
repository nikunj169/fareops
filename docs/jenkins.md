# Jenkins pipeline (Jenkinsfile)

Jenkins runs the course's CI/CD path: a push to `main` on GitHub triggers the job through
the **GitHub hook trigger for GITScm polling**. The job then lints and tests, builds the
four images, gates them with Trivy, pushes them to **Docker Hub**, and commits the new tags
to `fareops-gitops`. Flux applies that commit and Argo Rollouts canary-releases `fare-api`.
GitHub Actions (`.github/workflows/ci.yml`) stays the pull-request check. Its GHCR
`deploy` job is switched off while Jenkins deploys (`ENABLE_DEPLOY=false`), so the GitOps
repo only ever has one deployer.

## One-time setup (Homebrew `jenkins-lts` on the project Mac)

1. **Plugins**: Git, GitHub, Pipeline, Credentials Binding, JUnit (all already installed
   on the project Jenkins).
2. **Agent tools**: `python3.11`, `docker` (Colima), `docker buildx` (installed by
   `make up`). The Jenkinsfile puts `/opt/homebrew/bin` on `PATH`.
3. **Credentials** (Manage Jenkins → Credentials → System → Global):
   | ID | Kind | Value |
   |---|---|---|
   | `dockerhub` | Username with password | Docker Hub username + access token (Read & Write) |
   | `gitops-token` | Secret text | fine-grained PAT, `fareops-gitops` Contents: read and write |
4. **Job**: New Item → `fareops` → *Pipeline*.
   - *Build Triggers*: tick **GitHub hook trigger for GITScm polling**.
   - *Pipeline*: *Pipeline script from SCM* → Git →
     `https://github.com/nikunj169/fareops.git`, branch `*/main`, script path `Jenkinsfile`.
5. **Webhook**: GitHub repo → Settings → Webhooks → Add:
   `https://<public-jenkins-url>/github-webhook/`, content type `application/json`,
   event *Just the push event*. Jenkins listens on `127.0.0.1:8080`, so expose it with a
   tunnel first (for example `ngrok http 8080`, or a smee.io channel forwarding to
   `http://127.0.0.1:8080/github-webhook/`).
6. **Switch deployers**: `gh variable set ENABLE_DEPLOY --body false --repo nikunj169/fareops`.
7. **Docker Hub images must be public** (or add an `imagePullSecret`) so the cluster can
   pull `docker.io/<user>/fareops-*:<sha7>`.

Validate the Jenkinsfile without running it:

```bash
curl -u "<user>:<api-token>" -X POST -F "jenkinsfile=<Jenkinsfile" \
  http://127.0.0.1:8080/pipeline-model-converter/validate
```

## What each stage does

| Stage | Runs on | Result |
|---|---|---|
| Checkout | every build | `TAG` = short SHA (same tag scheme as GitHub Actions) |
| Lint and test | every build | `ruff check`, `pytest` with JUnit report |
| Build images | every build | `fareops-<svc>:<TAG>` for fare-api, trainer, loop-controller, mlflow |
| Trivy scan | every build | fails on fixable CRITICAL vulnerabilities |
| Push to Docker Hub | `main` only | `docker.io/<user>/fareops-<svc>:<TAG>` and `:latest` (`PLATFORMS` parameter) |
| Deploy (GitOps commit) | `main` and `DEPLOY` | `deploy: nikunj169/fareops@<TAG> (jenkins)` in `fareops-gitops` |

The deploy stage edits only the marker-tagged image lines (`scripts/set_marker.py`, the
same code the GitHub Actions deploy job uses). No `kubectl` call reaches the cluster from
CI: the cluster pulls its desired state from Git.
