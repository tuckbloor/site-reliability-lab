<script setup lang="ts">
import { Head, Link, useForm } from '@inertiajs/vue3';
import { computed, onMounted, onUnmounted, ref } from 'vue';
import InputError from '@/components/InputError.vue';
import PasswordInput from '@/components/PasswordInput.vue';
import PublicSiteLayout from '@/layouts/PublicSiteLayout.vue';
import '@/layouts/monitoring-site.css';
import '@/layouts/control-site.css';
import { dashboard } from '@/routes';
import { status, store } from '@/routes/control';
import { status as monitoring } from '@/routes/monitoring';

type Action =
    | 'start'
    | 'stop'
    | 'restart'
    | 'rolling_restart'
    | 'backup'
    | 'restore_drill'
    | 'deploy'
    | 'publish_deploy'
    | 'rollback';
type Operation = {
    id: number;
    actor: string;
    action: Action;
    target: string | null;
    status: 'queued' | 'running' | 'succeeded' | 'failed';
    summary: string | null;
    comment: string | null;
    commit_sha: string | null;
    github_run_id: number | null;
    created_at: string;
};
type Queue = { workerOnline: boolean; operations: Operation[] };
type Health = { online: boolean; detail: string };

const servers = [
    ...[1, 2, 3, 4].map((number) => ({
        id: 'web-' + number,
        name: 'Laravel web ' + number,
        kind: 'Docker',
    })),
    ...[1, 2].map((number) => ({
        id: 'lb-' + number,
        name: 'Load balancer ' + number,
        kind: 'HAProxy',
    })),
];

const labels: Record<Action, string> = {
    start: 'Start server',
    stop: 'Stop server',
    restart: 'Restart server',
    rolling_restart: 'Rolling restart',
    backup: 'Back up MySQL',
    restore_drill: 'Verify a restore',
    deploy: 'Build and deploy',
    publish_deploy: 'Publish and deploy',
    rollback: 'Roll back release',
};

const actions: { action: Action; text: string }[] = [
    {
        action: 'rolling_restart',
        text: 'Restart the four Docker app replicas one at a time. Check readiness after each one.',
    },
    {
        action: 'backup',
        text: 'Take a consistent backup of the live MySQL primary and calculate its checksum.',
    },
    {
        action: 'restore_drill',
        text: 'Restore the latest checksummed backup into an isolated MySQL process and verify its tables.',
    },
    {
        action: 'deploy',
        text: 'Build the current checkout and roll it out to Docker and Kubernetes locally.',
    },
    {
        action: 'publish_deploy',
        text: 'Name the commit, push to private GitHub main, wait for CI, and deploy that exact revision.',
    },
    {
        action: 'rollback',
        text: 'Return Docker and Kubernetes to the previous verified application image.',
    },
];

const queue = ref<Queue | null>(null);
const health = ref<Record<string, Health>>({});
const failed = ref(false);
const notice = ref('');
const selected = ref<{ action: Action; target: string | null } | null>(null);
const confirmation = ref<HTMLElement | null>(null);
const form = useForm<{
    action: Action;
    target: string | null;
    current_password: string;
    comment: string;
}>({ action: 'backup', target: null, current_password: '', comment: '' });
const requiresComment = computed(
    () =>
        selected.value !== null &&
        ['deploy', 'publish_deploy', 'rollback'].includes(
            selected.value.action,
        ),
);
const releaseRepository = 'https://github.com/tuckbloor/site-reliability-lab';
const busy = computed(
    () =>
        queue.value?.operations.some((operation) =>
            ['queued', 'running'].includes(operation.status),
        ) ?? false,
);
const locked = computed(
    () => busy.value || !queue.value?.workerOnline || form.processing,
);

let timer: ReturnType<typeof setInterval> | undefined;
let abort: AbortController | undefined;

async function refresh() {
    if (abort || document.hidden) return;
    abort = new AbortController();

    try {
        const options = {
            headers: { Accept: 'application/json' },
            signal: abort.signal,
        };
        const [operations, services] = await Promise.all([
            fetch(status.url(), options),
            fetch(monitoring.url(), options),
        ]);
        if (!operations.ok || !services.ok)
            throw new Error('Control data unavailable');

        queue.value = (await operations.json()) as Queue;
        health.value = (
            (await services.json()) as { services: Record<string, Health> }
        ).services;
        failed.value = false;
    } catch {
        failed.value = true;
    } finally {
        abort = undefined;
    }
}

function select(action: Action, target: string | null = null) {
    form.clearErrors();
    form.reset('current_password', 'comment');
    selected.value = { action, target };
    notice.value = '';
    requestAnimationFrame(() => confirmation.value?.focus());
}

function cancel() {
    selected.value = null;
    form.reset('current_password', 'comment');
    form.clearErrors();
}

function submit() {
    if (!selected.value || locked.value) return;
    form.action = selected.value.action;
    form.target = selected.value.target;
    form.post(store.url(), {
        preserveScroll: true,
        onSuccess: () => {
            cancel();
            notice.value =
                'Operation queued. Follow its status in the activity log.';
            void refresh();
        },
        onError: () => form.reset('current_password'),
        onHttpException: (response) => {
            if (response.status !== 429) return;
            form.reset('current_password');
            form.setError(
                'action',
                'Too many operation attempts. Wait a minute and try again.',
            );
            return false;
        },
    });
}

onMounted(() => {
    void refresh();
    timer = setInterval(refresh, 5000);
    document.addEventListener('visibilitychange', refresh);
});
onUnmounted(() => {
    if (timer) clearInterval(timer);
    abort?.abort();
    document.removeEventListener('visibilitychange', refresh);
});
</script>

<template>
    <Head title="Lab control" />
    <PublicSiteLayout :track-presence="false">
        <div class="sre-wrap sre-monitor-shell">
            <header class="sre-monitor-banner">
                <div>
                    <h1>Lab control</h1>
                    <p>
                        Manage serving capacity, recovery drills, and
                        application releases.
                    </p>
                </div>
                <div class="sre-actions">
                    <span
                        class="sre-monitor-state"
                        :data-online="queue?.workerOnline"
                        >{{
                            queue
                                ? queue.workerOnline
                                    ? 'Host worker online'
                                    : 'Host worker offline'
                                : 'Checking host worker'
                        }}</span
                    >
                    <Link
                        :href="dashboard()"
                        class="sre-button sre-button-outline"
                        >Monitoring dashboard</Link
                    >
                </div>
            </header>

            <p v-if="failed" class="sre-monitor-alert" role="alert">
                The latest control or health check failed. Values may be stale.
            </p>
            <p v-if="notice" class="sre-control-notice" role="status">
                {{ notice }}
            </p>
            <p v-if="busy" class="sre-control-notice" role="status">
                An operation is in progress. New actions unlock when it
                finishes.
            </p>

            <section
                v-if="selected"
                ref="confirmation"
                tabindex="-1"
                class="sre-monitor-section sre-monitor-box sre-control-confirm"
                aria-labelledby="confirm-operation"
            >
                <h2 id="confirm-operation">
                    {{ labels[selected.action]
                    }}<template v-if="selected.target">
                        · {{ selected.target }}</template
                    >
                </h2>
                <form @submit.prevent="submit">
                    <div v-if="requiresComment" class="mb-4">
                        <label for="release-comment">Release comment</label>
                        <textarea
                            id="release-comment"
                            v-model="form.comment"
                            name="release_note"
                            class="sre-release-comment"
                            rows="2"
                            maxlength="160"
                            autocomplete="off"
                            data-1p-ignore
                            data-lpignore="true"
                            required
                            placeholder="Describe the release in one line"
                            aria-describedby="release-comment-help"
                        ></textarea>
                        <p
                            id="release-comment-help"
                            class="sre-monitor-note mt-1"
                        >
                            {{
                                selected.action === 'publish_deploy'
                                    ? 'This becomes the GitHub commit message. Publishing pushes to main in the private lab repository and waits for CI before deployment.'
                                    : 'This appears in the operations log.'
                            }}
                        </p>
                        <InputError :message="form.errors.comment" />
                    </div>
                    <label for="control-password"
                        >Confirm with your current password</label
                    >
                    <PasswordInput
                        id="control-password"
                        v-model="form.current_password"
                        name="current_password"
                        autocomplete="current-password"
                        required
                    />
                    <InputError
                        :message="
                            form.errors.current_password ||
                            form.errors.action ||
                            form.errors.target
                        "
                    />
                    <div class="sre-actions mt-3">
                        <button
                            type="submit"
                            class="sre-button sre-button-dark"
                            :disabled="locked"
                        >
                            {{
                                form.processing
                                    ? 'Submitting…'
                                    : 'Confirm operation'
                            }}
                        </button>
                        <button
                            type="button"
                            class="sre-button sre-control-button"
                            :disabled="form.processing"
                            @click="cancel"
                        >
                            Cancel
                        </button>
                    </div>
                </form>
            </section>

            <section
                class="sre-monitor-section"
                aria-labelledby="control-servers"
            >
                <div class="sre-monitor-section-heading">
                    <h2 id="control-servers">Web servers and load balancers</h2>
                    <p class="sre-monitor-note">Refreshes every five seconds</p>
                </div>
                <div class="sre-monitor-services">
                    <article
                        v-for="server in servers"
                        :key="server.id"
                        class="sre-monitor-box"
                    >
                        <header class="sre-monitor-card-header">
                            <div>
                                <p class="sre-monitor-note">
                                    {{ server.kind }}
                                </p>
                                <h3>{{ server.name }}</h3>
                            </div>
                            <span
                                class="sre-monitor-state"
                                :data-online="health[server.id]?.online"
                            >
                                {{
                                    health[server.id]
                                        ? health[server.id]?.online
                                            ? 'Reachable'
                                            : 'Unavailable'
                                        : 'Checking'
                                }}
                            </span>
                        </header>
                        <div class="sre-actions sre-control-actions">
                            <button
                                v-if="!health[server.id]?.online"
                                class="sre-button sre-control-button"
                                type="button"
                                :disabled="locked || !health[server.id]"
                                @click="select('start', server.id)"
                            >
                                Start
                            </button>
                            <template v-else>
                                <button
                                    class="sre-button sre-control-button"
                                    type="button"
                                    :disabled="locked"
                                    @click="select('restart', server.id)"
                                >
                                    Restart
                                </button>
                                <button
                                    class="sre-button sre-control-button sre-control-stop"
                                    type="button"
                                    :disabled="locked"
                                    @click="select('stop', server.id)"
                                >
                                    Stop
                                </button>
                            </template>
                        </div>
                    </article>
                </div>
            </section>

            <section
                class="sre-monitor-section"
                aria-labelledby="control-maintenance"
            >
                <h2 id="control-maintenance">Maintenance and releases</h2>
                <div class="sre-monitor-services">
                    <article
                        v-for="item in actions"
                        :key="item.action"
                        class="sre-monitor-box sre-control-task"
                    >
                        <h3>{{ labels[item.action] }}</h3>
                        <p class="sre-monitor-note">{{ item.text }}</p>
                        <button
                            class="sre-button sre-control-button"
                            type="button"
                            :disabled="locked"
                            @click="select(item.action)"
                        >
                            {{ labels[item.action] }}
                        </button>
                    </article>
                </div>
            </section>

            <section
                class="sre-monitor-section"
                aria-labelledby="operation-activity"
            >
                <h2 id="operation-activity">Recent operations</h2>
                <div
                    v-if="queue?.operations.length"
                    class="sre-monitor-table-wrap"
                >
                    <table class="sre-monitor-table">
                        <thead>
                            <tr>
                                <th scope="col">Operation</th>
                                <th scope="col">Requested by</th>
                                <th scope="col">Status</th>
                                <th scope="col">Result</th>
                                <th scope="col">Requested</th>
                            </tr>
                        </thead>
                        <tbody>
                            <tr
                                v-for="operation in queue.operations"
                                :key="operation.id"
                            >
                                <th scope="row">
                                    {{ labels[operation.action]
                                    }}<span
                                        v-if="operation.target"
                                        class="sre-monitor-note"
                                    >
                                        · {{ operation.target }}</span
                                    >
                                </th>
                                <td>{{ operation.actor }}</td>
                                <td>
                                    <span
                                        class="sre-monitor-state capitalize"
                                        :data-online="
                                            operation.status === 'succeeded'
                                                ? true
                                                : operation.status === 'failed'
                                                  ? false
                                                  : undefined
                                        "
                                        >{{ operation.status }}</span
                                    >
                                </td>
                                <td>
                                    <p
                                        v-if="operation.comment"
                                        class="font-semibold break-words"
                                    >
                                        {{ operation.comment }}
                                    </p>
                                    <p>{{ operation.summary ?? '–' }}</p>
                                    <div
                                        v-if="
                                            operation.commit_sha ||
                                            operation.github_run_id
                                        "
                                        class="mt-1 flex flex-wrap gap-3"
                                    >
                                        <a
                                            v-if="operation.commit_sha"
                                            class="sre-text-link"
                                            :href="
                                                releaseRepository +
                                                '/commit/' +
                                                operation.commit_sha
                                            "
                                            >{{
                                                operation.commit_sha.slice(0, 7)
                                            }}</a
                                        >
                                        <a
                                            v-if="operation.github_run_id"
                                            class="sre-text-link"
                                            :href="
                                                releaseRepository +
                                                '/actions/runs/' +
                                                operation.github_run_id
                                            "
                                            >GitHub Actions</a
                                        >
                                    </div>
                                </td>
                                <td>
                                    <time :datetime="operation.created_at">{{
                                        new Date(
                                            operation.created_at,
                                        ).toLocaleTimeString()
                                    }}</time>
                                </td>
                            </tr>
                        </tbody>
                    </table>
                </div>
                <p v-else class="sre-monitor-box sre-monitor-note">
                    {{
                        queue
                            ? 'No operations recorded.'
                            : 'Loading operation history…'
                    }}
                </p>
            </section>
        </div>
    </PublicSiteLayout>
</template>
