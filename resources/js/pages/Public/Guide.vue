<script setup lang="ts">
import { Head, Link, usePage } from '@inertiajs/vue3';
import { computed, onMounted, ref, watch } from 'vue';
import PublicSiteLayout from '@/layouts/PublicSiteLayout.vue';
import {
    architecture,
    dashboard,
    exercises,
    login,
    operations,
    status,
} from '@/routes';

type GuideId = 'architecture' | 'exercises' | 'operations' | 'status';
type Section = { title: string; text: string; code?: string };
type Guide = {
    title: string;
    description: string;
    image?: string;
    alt?: string;
    sections: Section[];
    next: { label: string; href: string };
};
const props = defineProps<{ guide: GuideId }>();
const page = usePage();

const guides: Record<GuideId, Guide> = {
    architecture: {
        title: 'Architecture',
        description:
            'One website at the gateway, with two ways to run the same Laravel application.',
        image: '/lab-images/network-fibre.jpg',
        alt: 'Orange fibre cables connected to a network switch',
        sections: [
            {
                title: 'Gateway and load balancing',
                text: 'The gateway accepts traffic on port 38080. In normal operation it chooses a healthy HAProxy load balancer, which sends the request to one of four identical Laravel containers.',
            },
            {
                title: 'Kubernetes fallback',
                text: 'If neither HAProxy load balancer passes its health check, the gateway sends traffic to a Kubernetes Service in the local kind cluster. The Service distributes requests to four ready pods running the same application image.',
            },
            {
                title: 'Shared Redis sessions and cache',
                text: 'Both deployments use the same Redis service. A browser session stays valid as the gateway moves requests between replicas and between Docker and Kubernetes.',
            },
            {
                title: 'External MAMP MySQL',
                text: 'Laravel reads and writes through MySQL 1. MySQL 2–4 receive changes as read-only replicas. All four instances run on Windows outside Docker and Kubernetes. MySQL promotion is a separate operation.',
            },
        ],
        next: { label: 'Try a lab exercise', href: exercises.url() },
    },
    exercises: {
        title: 'Lab exercises',
        description:
            'Work through a baseline, a controlled failure, and recovery. Run these commands in your own local lab checkout.',
        image: '/lab-images/lab-workbench.jpg',
        alt: 'A laptop and network hardware on a lab workbench',
        sections: [
            {
                title: 'Observe request distribution',
                text: 'Run the request several times. Compare the X-Lab-Instance response header. The URL and app stay the same while the serving replica changes.',
                code: 'curl.exe -sS -D - -o NUL http://localhost:38080/up',
            },
            {
                title: 'Rehearse Kubernetes failover',
                text: 'Sign in at the gateway first. Stop the two lab load balancers, allow their health checks to update, then reload the signed-in dashboard at the same URL. A Kubernetes pod should serve the request. Run the start command as soon as you finish the check.',
                code: 'docker compose stop lb-1 lb-2\n# Reload the same dashboard and check the session.\ndocker compose start lb-1 lb-2',
            },
            {
                title: 'Verify the database roles',
                text: 'Open Monitoring and compare the four MySQL cards. The primary should report that it accepts writes. Each replica should report that it is read-only and replication is running.',
            },
        ],
        next: { label: 'Read the operations runbook', href: operations.url() },
    },
    operations: {
        title: 'Operations runbook',
        description:
            'Use these checks to narrow down a failure before you restart anything.',
        sections: [
            {
                title: 'Check what a visitor can reach',
                text: 'Check the gateway first. An HTTP 200 from the health endpoint confirms that the gateway reached Laravel. Use the signed-in dashboard to check the dependencies.',
                code: 'curl.exe -I http://localhost:38080/up',
            },
            {
                title: 'Check Docker and Kubernetes',
                text: 'Inspect the current container state and compare it with the Kubernetes deployment. A healthy website can still have a degraded layer if another path is serving traffic.',
                code: 'docker compose ps\nkubectl --context kind-sre-lab -n site-reliability-lab get deployments,pods',
            },
            {
                title: 'Check MySQL and Redis',
                text: 'Use Monitoring for the Redis PING and the MySQL role checks. If the primary is unavailable, investigate it before considering promotion. The app’s web failover does not promote a MySQL replica.',
            },
            {
                title: 'Verify a backup and restore',
                text: 'Run the restore drill before changing database roles. It checks a consistent dump and restores it into a separate MAMP process on port 33201. The verification report records integrity checks and elapsed recovery time.',
                code: './ops/verify-mysql-backup.ps1',
            },
            {
                title: 'Check replication before a promotion',
                text: 'Check that all three replicas have applied the primary’s captured GTID position. The command leaves roles unchanged. For a live promotion, fence the old writer first and confirm the selected replica is current before directing Laravel to it.',
                code: './ops/check-mysql-promotion.ps1',
            },
            {
                title: 'Release and rollback',
                text: 'The release command rolls out the same image to Kubernetes and the Docker replicas, and checks the gateway. Roll back to the previous verified image when the database schema remains compatible.',
                code: './ops/release-lab.ps1\n./ops/release-lab.ps1 -Rollback',
            },
            {
                title: 'Record what happened',
                text: 'Write down when the issue started, which requests failed, what changed, and how you confirmed recovery. Use the browser result as well as the infrastructure checks.',
            },
        ],
        next: { label: 'Check website status', href: status.url() },
    },
    status: {
        title: 'Website status',
        description:
            'Check whether the gateway can serve Laravel from this browser.',
        sections: [
            {
                title: 'What this check covers',
                text: 'This page checks Laravel’s /up endpoint through the same website address. A successful response confirms the request reached the app. Open Monitoring to inspect load balancers, web replicas, Redis and MySQL individually.',
            },
        ],
        next: { label: 'See the architecture', href: architecture.url() },
    },
};

const current = computed(() => guides[props.guide]);
const check = ref<'idle' | 'checking' | 'ready' | 'unavailable'>('idle');
const checked = ref<string>();
async function refresh() {
    if (check.value === 'checking') return;
    check.value = 'checking';
    try {
        const response = await fetch('/up', {
            cache: 'no-store',
            signal: AbortSignal.timeout(4000),
        });
        check.value = response.ok ? 'ready' : 'unavailable';
    } catch {
        check.value = 'unavailable';
    }
    checked.value = new Date().toLocaleTimeString();
}
onMounted(() => {
    if (props.guide === 'status') void refresh();
});
watch(
    () => props.guide,
    (guide) => {
        if (guide === 'status') void refresh();
    },
);
</script>

<template>
    <Head :title="current.title"
        ><meta name="description" :content="current.description"
    /></Head>

    <PublicSiteLayout>
        <header class="sre-guide-header">
            <div
                class="sre-wrap sre-guide-grid"
                :class="{ 'sre-guide-with-image': current.image }"
            >
                <div>
                    <h1>{{ current.title }}</h1>
                    <p>{{ current.description }}</p>
                </div>
                <img
                    v-if="current.image"
                    :src="current.image"
                    :alt="current.alt"
                    width="1200"
                    height="800"
                />
            </div>
        </header>

        <div class="sre-wrap sre-guide-body">
            <section
                v-if="guide === 'status'"
                class="sre-status-panel"
                aria-label="Live website check"
            >
                <div aria-live="polite">
                    <p class="sre-status-label" :data-status="check">
                        <span aria-hidden="true"></span>
                        {{
                            check === 'ready'
                                ? 'Website reachable'
                                : check === 'unavailable'
                                  ? 'Health check failed'
                                  : 'Checking website'
                        }}
                    </p>
                    <p v-if="checked">Last checked {{ checked }}</p>
                </div>
                <button
                    type="button"
                    class="sre-button sre-button-dark"
                    :disabled="check === 'checking'"
                    @click="refresh"
                >
                    Check again
                </button>
            </section>
            <section
                v-for="section in current.sections"
                :key="section.title"
                class="sre-guide-section"
            >
                <h2>{{ section.title }}</h2>
                <div>
                    <p>{{ section.text }}</p>
                    <pre
                        v-if="section.code"
                    ><code>{{ section.code }}</code></pre>
                </div>
            </section>

            <nav class="sre-guide-next sre-actions" aria-label="Next steps">
                <Link
                    class="sre-button sre-button-dark"
                    :href="current.next.href"
                    >{{ current.next.label }}</Link
                >
                <Link
                    v-if="guide !== 'operations'"
                    class="sre-text-link"
                    :href="page.props.auth.user ? dashboard() : login()"
                    >Open monitoring</Link
                >
            </nav>
        </div>
    </PublicSiteLayout>
</template>
