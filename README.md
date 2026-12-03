# Site Reliability Lab

One Laravel website on a Windows lab host, with four Docker web replicas, two HAProxy load balancers, and four Kubernetes fallback pods. All web replicas run the same application. Use the lab to observe traffic, session continuity, dependency health, and releases from a single website.

- [Architecture and connections](#architecture-and-connections)
- [Starting and checking the lab](#starting-and-checking-the-lab)
- [Illustrated user guide](#illustrated-user-guide)
- [Build and deploy vs. Publish and deploy](#build-and-deploy-vs-publish-and-deploy)
- [Publishing this guide](#publishing-this-guide)

## Architecture and connections

### HTTP traffic through HAProxy

```mermaid
flowchart LR
    Browser["Browser · localhost:38080"] --> GW["Gateway · HAProxy"]
    GW -->|"Active · round robin"| L1["HAProxy 1"]
    GW -->|"Active · round robin"| L2["HAProxy 2"]
    L1 -->|"Round robin"| Web
    L2 -->|"Round robin"| Web
    GW -. "Backup when both LB endpoints are unavailable" .-> KSvc["Kubernetes NodePort · 30080"]
    KSvc --> Pods["4 Kubernetes Laravel pods"]
    subgraph Web["Shared Docker upstream pool"]
        direction TB
        W1["Laravel web 1"]
        W2["Laravel web 2"]
        W3["Laravel web 3"]
        W4["Laravel web 4"]
    end
```

Both load balancers use the same four upstreams. The gateway checks each load balancer's `/up` endpoint. Each load balancer checks `/up` on every web replica. The HAProxy checks run every second and require two consecutive failures to mark a target down and two successes to bring it back. `/ready` is the separate application readiness check used by Lab Control.

### Shared MySQL and Redis

```mermaid
flowchart LR
    D["4 Docker Laravel replicas"]
    K["4 Kubernetes Laravel pods"]
    D -->|"Application reads and writes"| M1["MAMP primary · 33101"]
    K -->|"Application reads and writes"| M1
    M1 -->|"Replication"| M2["MAMP replica · 33102"]
    M1 -->|"Replication"| M3["MAMP replica · 33103"]
    M1 -->|"Replication"| M4["MAMP replica · 33104"]
    D -->|"redis-router:6379"| R["Redis router · HAProxy TCP"]
    K -->|"host.docker.internal:36379"| R
    R -->|"Sessions and cache"| P["Current writable Redis primary"]
    S["3 Sentinel voters"] -. "Elect a primary from 3 Redis nodes" .-> P
```

MySQL replication runs behind Laravel's primary connection. Redis and MySQL are shared by both web tiers, so changing web tiers keeps the same application data and session store.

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

Open `/` for the lab overview. Follow the top navigation to Architecture, Exercises, Runbook, or Status. Sign in to access the live dashboard and, with operator access, Lab Control.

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

### Stop, start, and restart a server

```mermaid
sequenceDiagram
    actor Admin as Operator
    participant UI as Lab Control
    participant Worker as Windows ops worker
    participant Docker as Docker Compose
    participant HA as HAProxy
    Admin->>UI: Choose Stop, Start, or Restart and confirm password
    UI->>Worker: Queue the operation
    Worker->>Worker: Check gateway readiness
    opt Stop or Restart
        Worker->>Worker: Require 2 other ready web replicas and 1 ready load balancer
    end
    Worker->>Docker: Run the requested action on the selected service
    Docker-->>Worker: Service stopped or started
    HA->>Docker: Check the affected endpoint and update routing
    Worker->>Worker: Verify stopped state or target readiness, then check gateway
    Worker-->>UI: Record operation outcome
```

1. Open **Lab Control** and find the web server or load balancer by name. Confirm you can reach the gateway and the **Host worker** is online.
2. Click **Stop** on one target, enter your current password, and wait for the operation to finish. A stopped web replica is removed from both balancers' healthy upstreams. A stopped balancer leaves the other balancer serving the same web pool.
3. Check **Dashboard** and refresh the site through port `38080`. The host worker intentionally preserves two ready web replicas and one ready load balancer, so the normal switches cannot take the entire Docker entry tier offline.
4. Click **Start** to bring the stopped service back. Once it passes its health checks, HAProxy includes it in routing again. Use **Restart** for one running service, or **Rolling restart** for the four Docker web replicas in order.

## Build and deploy vs. Publish and deploy

```mermaid
flowchart LR
    Start["Operator confirms in Lab Control"] --> Local["Build and deploy"]
    Start --> Publish["Publish and deploy"]
    Local --> Checkout["Build the current checkout"]
    Publish --> Commit["Commit with release comment"]
    Commit --> GitHub["Push to GitHub main"]
    GitHub --> CI{"CI passed?"}
    CI -->|"Yes"| Exact["Build the exact commit"]
    CI -->|"No"| Hold["Keep the current deployment"]
    Checkout --> Rollout["Roll out to Docker and Kubernetes"]
    Exact --> Rollout
    Rollout --> Verify["Verify through the gateway"]
```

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
