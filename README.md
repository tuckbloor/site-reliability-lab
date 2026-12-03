# Site Reliability Lab

One Laravel website on a Windows lab host, with four Docker web replicas, two HAProxy load balancers, and four Kubernetes fallback pods. All web replicas run the same application. Use the lab to observe traffic, session continuity, dependency health, and releases from a single website.

- [Architecture and connections](#architecture-and-connections)
- [Starting and checking the lab](#starting-and-checking-the-lab)
- [Illustrated user guide](#illustrated-user-guide)
- [Build and deploy vs. Publish and deploy](#build-and-deploy-vs-publish-and-deploy)
- [Publishing this guide](#publishing-this-guide)

## Architecture and connections

| Component | How it connects | Where to check |
| --- | --- | --- |
| Gateway | The browser opens `http://localhost:38080`. The gateway sends traffic through the two Docker HAProxy load balancers and can fall back to the Kubernetes web tier. | Home, Status, Dashboard, `/ready` |
| Docker | Both load balancers serve the same four Laravel web replicas. | Dashboard and Lab Control |
| Kubernetes | The kind cluster runs four fallback replicas of the same Laravel image. | Dashboard, Status, and Kubernetes rollout status |
| External MySQL | Laravel connects to the writable MAMP primary on port `33101`. Three read-only replicas on `33102`, `33103`, and `33104` replicate the primary and are monitored separately. | Dashboard and MySQL checks |
| Redis | Docker uses `redis-router:6379`. The Windows host uses `127.0.0.1:36379`, and the Kubernetes pods use `host.docker.internal:36379`. The Redis router follows the primary selected by Sentinel. Laravel uses Redis for sessions and cache. | Dashboard and Status |
| Ops worker | Lab Control queues approved operations. A Windows worker executes Docker, Kubernetes, MySQL, and GitHub actions and records the outcome. | Lab Control's operation history |
| GitHub | A publish pushes a commit to private `main`. GitHub Actions checks the code and builds and smoke-tests an image. The local worker rolls out the exact source commit after CI succeeds. | Lab Control and the repository's Actions tab |

The entire lab shares one physical host. A physical host outage takes the lab offline. MySQL promotion remains an operator action. The restore verification uses an isolated database process. Rolling back the application selects the previous verified image and does not restore database data.

## Starting and checking the lab

### Existing Windows installation

1. Start Docker Desktop and use PowerShell in the repository root. Run `docker compose -f compose.yaml -f compose.k8s.yaml ps` and check that the gateway, load balancers, web replicas, Redis services, and observer are running.
2. If the lab MySQL processes are stopped, run `pwsh -File ops/start-mamp-mysql.ps1`. The script uses the MAMP binaries and the lab data directory. Run `pwsh -File ops/check-mysql-promotion.ps1` to check the primary role and replica replication positions.
3. Check the Kubernetes tier with `kubectl --context kind-sre-lab -n site-reliability-lab get deployment sre-lab`. Expect four ready replicas on a healthy deployment.
4. Open [the lab](http://localhost:38080/) and [readiness endpoint](http://localhost:38080/ready). Readiness should return HTTP 200. Log in and use the dashboard to check the dependency details.
5. Keep one Windows operations worker running. If the existing worker is stopped, launch `php artisan lab:work-operations` from the repository root using the configured Windows host environment.

### Configuration files

- The host `.env` supplies settings for host-side Laravel commands and the worker.
- Copy `infrastructure/runtime.env.example` to `infrastructure/local/runtime.env` when provisioning the container runtime. Fill in the lab database credentials, one shared Laravel app key, and the appropriate operator IDs. The Kubernetes deploy script loads this runtime file into a Secret. Compose passes it to the web containers.
- The checked-in `.env.example` mirrors the supplied development profile. Its legacy database write/read entries on ports `3306`–`3309` are not consumed by the deployed Laravel database configuration. The live four-MAMP deployment uses the runtime file and ports `33101`–`33104`. Later duplicate environment keys in the development profile take precedence.
- Fresh infrastructure also requires Docker Desktop, kind, kubectl, the MAMP MySQL binaries, PowerShell, PHP dependencies for the worker, and GitHub CLI authentication for publishing. Provision the MySQL lab instances before running `ops/configure-mamp-replication.ps1`. Keep the runtime secrets and MySQL monitor credential local.

## Illustrated user guide

The screenshots show the real application running in an isolated demo environment. Account details are examples and health indicators reflect that preview.

### Home

Open `/` for the lab overview. Follow the top navigation to Architecture, Exercises, Runbook, or Status. Choose **Log in** or **Register** to access the dashboard.

![Site Reliability Lab home page](docs/images/home.png)

### Architecture

Open `/architecture` to follow a request from the gateway to the web tier and its dependencies. Use this page when you want to understand what the dashboard is measuring.

![Architecture page](docs/images/architecture.png)

### Exercises

Open `/exercises` and choose a scenario. Record the starting state and compare it with the Dashboard and Status views after the exercise.

![Lab exercises page](docs/images/exercises.png)

### Runbook

Open `/runbook` for guidance when a health check, a server, or a release needs attention. Compare the symptoms with the live dashboard before using an operations control.

![Operations runbook page](docs/images/runbook.png)

### Status

Open `/status` for the public-facing status view. Use `/ready` when you need an HTTP readiness check.

![Public status page](docs/images/status.png)

### Log in

Open `/login` and enter your account email and password. Once signed in, use **Dashboard**. Operators also see **Lab control**.

![Login page](docs/images/login.png)

### Register

Open `/register`, enter your name, email, and password, then submit the form. Lab operation access is assigned separately through the operator configuration.

![Registration page](docs/images/register.png)

### Forgot password

Open `/forgot-password`, enter your account email, and request the reset link. On a lab configured with the log mailer, the message goes to the Laravel log instead of a mailbox.

![Forgot password page](docs/images/forgot-password.png)

### Reset password

Open the reset link you received for your own account, enter a new password, and confirm it. Use that password to log in again.

![Reset password page with demo email](docs/images/reset-password.png)

### Dashboard

Open `/dashboard` to see the live monitoring view. The app polls about every five seconds. Use the presence and instance details to see which web server is handling activity, and check database, Redis, and service health in the same view.

![Live dashboard with demo account](docs/images/dashboard.png)

### Lab Control

Open `/control` with an operator account. Select an operation, review the confirmation, enter your current password, and watch the queue for the outcome.

| Action | When to use it |
| --- | --- |
| Server switches | Enable or disable an individual web server when practicing maintenance or failover. |
| Rolling restart | Restart Docker web replicas in sequence with a readiness check after each one. |
| Back up MySQL | Produce a checksummed backup of the live primary. |
| Verify a restore | Restore the latest checksummed backup into an isolated MySQL process and verify its tables. |
| Build and deploy | Try the current source checkout on the local lab. |
| Publish and deploy | Commit with a release comment, push to GitHub, wait for CI, and deploy that revision. |
| Rollback | Restore the previous verified application image where one is recorded. |

![Lab Control actions and operation history](docs/images/lab-control.png)

### Inventory

Open `/inventory` to record the systems you want to track. Add a name, type, environment, and optional location. Use **Edit** or **Remove** to maintain the list. Inventory entries are records and do not provision or switch servers.

![Infrastructure inventory](docs/images/inventory.png)

### Profile

Open `/settings/profile` from your account settings to update your name or email.

![Profile settings](docs/images/profile.png)

### Security

Open `/settings/security` to change your password using your current password.

![Security settings](docs/images/security.png)

### Appearance

Open `/settings/appearance` to choose the interface theme.

![Appearance settings](docs/images/appearance.png)

## Build and deploy vs. Publish and deploy

| | Build and deploy | Publish and deploy |
| --- | --- | --- |
| Source | The current local source checkout | The exact commit submitted to GitHub |
| GitHub | Local operation only | Creates or retries a commit, pushes it to private `main`, and waits for that commit's GitHub Actions run |
| Rollout | Builds the checkout and updates Docker and Kubernetes | After CI succeeds, builds from the exact commit and updates Docker and Kubernetes |
| Use it for | Testing work locally | Sharing a reviewed change and recording a traceable release |

For **Publish and deploy**, start on local `main` synced with GitHub. Keep the intended changes in the working tree and leave the staging area clear. In Lab Control, select **Publish and deploy**, enter a short release comment such as `Add illustrated lab user guide`, confirm with your current password, and submit. That comment becomes the Git commit message. Follow the operation history and the linked GitHub Actions run. If CI fails, the publish can be visible on GitHub while the local deployment stays on its existing image.

## Publishing this guide

1. Extract the ZIP into the Laravel repository root so `README.md` is at the top level and `docs/images/` contains the PNG files.
2. Open the README locally and review the images. Run `git status --short` to confirm that the intended changes are the README and the screenshots. Keep the ZIP itself outside the repository.
3. Use **Publish and deploy** and enter a release comment. Once the commit is on GitHub, open the repository home page. The README uses relative image links so GitHub renders the screenshots from the same commit. Anyone viewing this private repository needs repository access.
