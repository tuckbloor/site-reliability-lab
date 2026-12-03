<script setup lang="ts">
import { Head } from '@inertiajs/vue3';
import { computed, onMounted, onUnmounted, ref } from 'vue';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import PublicSiteLayout from '@/layouts/PublicSiteLayout.vue';
import '@/layouts/monitoring-site.css';
import { status } from '@/routes/monitoring';

type Widget = { id: string; title: string; group: string; visible: boolean };
type Service = { online: boolean; detail: string; address: string };
type Visitor = {
    id: string;
    name: string;
    signedIn: boolean;
    instance: string;
    database: string;
    databaseName: string;
    seenAt: number;
};
type Reliability = {
    latest: { at: number; ok: boolean; elapsedMs: number; status: number };
    samples: number;
    successful: number;
    expectedSamples: number;
    availability: number;
    p95Ms: number | null;
    incidents: { openedAt: number; resolvedAt: number | null }[];
};

type Snapshot = {
    reliability: Reliability | null;
    checkedAt: string;
    services: Record<string, Service>;
    visitor: Visitor;
    presence: {
        available: boolean;
        windowSeconds: number;
        visitors: Visitor[];
    };
    sessionDriver: string;
};

const defaults: Widget[] = [
    ...[1, 2].map((i) => ({
        id: 'lb-' + i,
        title: 'Load balancer ' + i,
        group: 'HAProxy',
        visible: true,
    })),
    ...[1, 2, 3, 4].map((i) => ({
        id: 'web-' + i,
        title: 'HTTP server ' + i,
        group: 'Docker',
        visible: true,
    })),
    ...[1, 2, 3, 4].map((i) => ({
        id: 'mysql-' + i,
        title: 'MySQL ' + i,
        group: 'MAMP',
        visible: true,
    })),
    { id: 'redis', title: 'Redis', group: 'Cache and sessions', visible: true },
];
const storageKey = 'sre-lab-monitoring-layout-v1';
const layout = ref<Widget[]>(defaults.map((widget) => ({ ...widget })));
const draft = ref<Widget[] | null>(null);
const snapshot = ref<Snapshot | null>(null);
const failed = ref(false);
const loading = ref(false);
const visible = computed(() => layout.value.filter((widget) => widget.visible));
const online = computed(
    () =>
        Object.values(snapshot.value?.services ?? {}).filter(
            (service) => service.online,
        ).length,
);
const checked = computed(() =>
    snapshot.value
        ? new Date(snapshot.value.checkedAt).toLocaleTimeString()
        : '',
);
const visitors = computed(() => snapshot.value?.presence.visitors ?? []);
const reliability = computed(() => snapshot.value?.reliability ?? null);
const probeStale = computed(() => {
    if (!snapshot.value || !reliability.value) return false;
    return (
        Date.parse(snapshot.value.checkedAt) / 1000 -
            reliability.value.latest.at >
        180
    );
});
const formatProbeTime = (time: number) =>
    new Date(time * 1000).toLocaleString();

const presenceAvailable = computed(
    () => snapshot.value?.presence.available ?? false,
);
const signedIn = computed(
    () => visitors.value.filter((visitor) => visitor.signedIn).length,
);

function instancePlatform(instance: string) {
    if (instance.startsWith('sre-lab-')) return 'Kubernetes';
    if (instance.startsWith('web-')) return 'Docker';
    return 'Local development';
}

let timer: ReturnType<typeof setInterval> | undefined;
let activeRequest: AbortController | undefined;

function restoreLayout() {
    try {
        const saved: Widget[] = JSON.parse(
            localStorage.getItem(storageKey) ?? '[]',
        );
        if (!Array.isArray(saved)) return;
        const resolved = new Map<string, Widget>();
        for (const item of saved) {
            const fallback = defaults.find((widget) => widget.id === item?.id);
            if (
                fallback &&
                typeof item.title === 'string' &&
                typeof item.visible === 'boolean'
            ) {
                resolved.set(fallback.id, {
                    ...fallback,
                    title: item.title.slice(0, 60) || fallback.title,
                    visible: item.visible,
                });
            }
        }
        for (const widget of defaults) {
            if (!resolved.has(widget.id))
                resolved.set(widget.id, { ...widget });
        }
        layout.value = [...resolved.values()];
    } catch {
        layout.value = defaults.map((widget) => ({ ...widget }));
    }
}

function edit() {
    draft.value = layout.value.map((widget) => ({ ...widget }));
}

function move(index: number, direction: number) {
    if (!draft.value) return;
    const target = index + direction;
    const current = draft.value[index];
    const other = draft.value[target];
    if (current && other) {
        draft.value[index] = other;
        draft.value[target] = current;
    }
}

function save() {
    if (!draft.value) return;
    layout.value = draft.value.map((widget) => ({
        ...widget,
        title:
            widget.title.trim() ||
            defaults.find((item) => item.id === widget.id)?.title ||
            widget.id,
    }));
    try {
        localStorage.setItem(storageKey, JSON.stringify(layout.value));
    } catch {
        // The current layout can still be used if browser storage is unavailable.
    }
    draft.value = null;
}

async function refresh() {
    if (loading.value) return;
    loading.value = true;
    activeRequest = new AbortController();

    try {
        const response = await fetch(status.url(), {
            headers: { Accept: 'application/json' },
            signal: activeRequest.signal,
        });
        if (!response.ok) throw new Error('Monitoring request failed');
        snapshot.value = (await response.json()) as Snapshot;
        failed.value = false;
    } catch {
        failed.value = true;
    } finally {
        loading.value = false;
    }
}

onMounted(() => {
    restoreLayout();
    void refresh();
    timer = setInterval(refresh, 5000);
});

onUnmounted(() => {
    if (timer) clearInterval(timer);
    activeRequest?.abort();
});
</script>

<template>
    <Head title="Monitoring dashboard" />
    <PublicSiteLayout :track-presence="false">
        <div class="sre-wrap sre-monitor-shell">
            <header class="sre-monitor-banner">
                <div>
                    <h1>Lab monitoring</h1>
                    <p>
                        {{
                            snapshot
                                ? 'Last checked at ' + checked
                                : 'Checking lab services…'
                        }}
                        · Refreshes every five seconds
                    </p>
                </div>
                <div class="sre-actions">
                    <button
                        type="button"
                        class="sre-button sre-button-outline"
                        :disabled="loading"
                        @click="refresh"
                    >
                        Refresh
                    </button>
                    <button
                        v-if="!draft"
                        type="button"
                        class="sre-button sre-button-orange"
                        @click="edit"
                    >
                        Edit dashboard
                    </button>
                </div>
            </header>

            <div v-if="failed" role="alert" class="sre-monitor-alert">
                The latest check failed. The dashboard is showing the last
                successful result.
            </div>

            <dl class="sre-monitor-checks">
                <div>
                    <dt>Services reachable</dt>
                    <dd>
                        {{ snapshot ? online + ' / ' + defaults.length : '–' }}
                    </dd>
                </div>
                <div>
                    <dt>Signed-in sessions</dt>
                    <dd>{{ presenceAvailable ? signedIn : '–' }}</dd>
                </div>
                <div>
                    <dt>Guest sessions</dt>
                    <dd>
                        {{
                            presenceAvailable ? visitors.length - signedIn : '–'
                        }}
                    </dd>
                </div>
            </dl>
            <section
                class="sre-monitor-section"
                aria-labelledby="reliability-history"
            >
                <div class="sre-monitor-section-heading">
                    <h2 id="reliability-history">Reliability history</h2>
                    <p class="sre-monitor-note">
                        One gateway readiness probe per minute · Rolling 24
                        hours
                    </p>
                </div>
                <div v-if="reliability">
                    <p v-if="probeStale" class="sre-monitor-alert" role="alert">
                        No recent probe results. Check the background observer.
                    </p>
                    <dl class="sre-monitor-connection">
                        <div class="sre-monitor-box">
                            <dt>Sampled availability · Target 99.9%</dt>
                            <dd>{{ reliability.availability.toFixed(2) }}%</dd>
                            <p class="sre-monitor-note">
                                {{ reliability.successful }} of
                                {{ reliability.samples }} observed checks passed
                            </p>
                        </div>
                        <div class="sre-monitor-box">
                            <dt>95th-percentile response time</dt>
                            <dd>
                                {{
                                    reliability.p95Ms === null
                                        ? 'No successful checks'
                                        : reliability.p95Ms + ' ms'
                                }}
                            </dd>
                            <p class="sre-monitor-note">
                                Successful readiness requests
                            </p>
                        </div>
                        <div class="sre-monitor-box">
                            <dt>Probe coverage</dt>
                            <dd>
                                {{ reliability.samples }} /
                                {{ reliability.expectedSamples }}
                            </dd>
                            <p class="sre-monitor-note">
                                Latest check
                                {{ formatProbeTime(reliability.latest.at) }}
                            </p>
                        </div>
                    </dl>
                    <div class="sre-monitor-box mt-3">
                        <h3 class="mb-2 text-lg">Availability incidents</h3>
                        <ul
                            v-if="reliability.incidents.length"
                            class="grid gap-2"
                        >
                            <li
                                v-for="incident in reliability.incidents"
                                :key="incident.openedAt"
                                class="flex flex-wrap items-center gap-2 text-sm"
                            >
                                <span
                                    class="sre-monitor-state"
                                    :data-online="incident.resolvedAt !== null"
                                    >{{
                                        incident.resolvedAt
                                            ? 'Resolved'
                                            : 'Open'
                                    }}</span
                                >
                                <span
                                    >Started
                                    {{
                                        formatProbeTime(incident.openedAt)
                                    }}</span
                                >
                                <span
                                    v-if="incident.resolvedAt"
                                    class="sre-monitor-note"
                                    >Resolved
                                    {{
                                        formatProbeTime(incident.resolvedAt)
                                    }}</span
                                >
                            </li>
                        </ul>
                        <p v-else class="sre-monitor-note">
                            No confirmed outages recorded.
                        </p>
                    </div>
                </div>
                <p v-else class="sre-monitor-box sre-monitor-note">
                    Waiting for the first background readiness probe.
                </p>
            </section>

            <section
                class="sre-monitor-section"
                aria-labelledby="your-connection"
            >
                <h2 id="your-connection">Your connection</h2>
                <dl class="sre-monitor-connection">
                    <div class="sre-monitor-box">
                        <dt>Signed in as</dt>
                        <dd>{{ snapshot?.visitor.name ?? 'Checking…' }}</dd>
                        <p v-if="snapshot" class="sre-monitor-note">
                            Session storage · {{ snapshot.sessionDriver }}
                        </p>
                    </div>
                    <div class="sre-monitor-box">
                        <dt>Serving instance</dt>
                        <dd class="sre-monitor-mono">
                            {{ snapshot?.visitor.instance ?? 'Checking…' }}
                        </dd>
                        <p v-if="snapshot" class="sre-monitor-note">
                            {{ instancePlatform(snapshot.visitor.instance) }}
                        </p>
                    </div>
                    <div class="sre-monitor-box">
                        <dt>Database connection</dt>
                        <dd>{{ snapshot?.visitor.database ?? 'Checking…' }}</dd>
                        <p
                            v-if="snapshot"
                            class="sre-monitor-note sre-monitor-mono"
                        >
                            {{ snapshot.visitor.databaseName }}
                        </p>
                    </div>
                </dl>
            </section>

            <section
                class="sre-monitor-section"
                aria-labelledby="active-visitors"
            >
                <div class="sre-monitor-section-heading">
                    <h2 id="active-visitors">Active visitors</h2>
                    <p v-if="presenceAvailable" class="sre-monitor-note">
                        Sessions seen in the last
                        {{ snapshot?.presence.windowSeconds }} seconds
                    </p>
                </div>
                <div v-if="visitors.length" class="sre-monitor-table-wrap">
                    <table class="sre-monitor-table">
                        <thead>
                            <tr>
                                <th scope="col">Visitor</th>
                                <th scope="col">Session</th>
                                <th scope="col">Serving instance</th>
                                <th scope="col">Database</th>
                                <th scope="col">Last seen</th>
                            </tr>
                        </thead>
                        <tbody>
                            <tr v-for="visitor in visitors" :key="visitor.id">
                                <th scope="row">
                                    {{ visitor.name
                                    }}<span
                                        v-if="
                                            visitor.id === snapshot?.visitor.id
                                        "
                                        class="sre-monitor-note"
                                    >
                                        (you)</span
                                    >
                                </th>
                                <td>
                                    <span class="sre-monitor-state">{{
                                        visitor.signedIn ? 'Signed in' : 'Guest'
                                    }}</span>
                                </td>
                                <td>
                                    <span class="sre-monitor-mono">{{
                                        visitor.instance
                                    }}</span
                                    ><br /><span class="sre-monitor-note">{{
                                        instancePlatform(visitor.instance)
                                    }}</span>
                                </td>
                                <td>
                                    {{ visitor.database }}<br /><span
                                        class="sre-monitor-note sre-monitor-mono"
                                        >{{ visitor.databaseName }}</span
                                    >
                                </td>
                                <td>
                                    <time
                                        :datetime="
                                            new Date(
                                                visitor.seenAt * 1000,
                                            ).toISOString()
                                        "
                                        >{{
                                            new Date(
                                                visitor.seenAt * 1000,
                                            ).toLocaleTimeString()
                                        }}</time
                                    >
                                </td>
                            </tr>
                        </tbody>
                    </table>
                </div>
                <div v-else class="sre-monitor-box sre-monitor-note">
                    {{
                        !snapshot
                            ? 'Checking visitors…'
                            : presenceAvailable
                              ? 'No active sessions.'
                              : 'The visitor list is currently unavailable.'
                    }}
                </div>
            </section>

            <section v-if="draft" class="sre-monitor-box sre-monitor-editor">
                <h2>Dashboard layout</h2>
                <div
                    v-for="(widget, index) in draft"
                    :key="widget.id"
                    class="mb-2 flex flex-wrap items-center gap-2"
                >
                    <label class="flex items-center gap-2 text-sm">
                        <input v-model="widget.visible" type="checkbox" />
                        <span class="w-24">{{ widget.id }}</span>
                    </label>
                    <Input
                        v-model="widget.title"
                        maxlength="60"
                        :aria-label="'Label for ' + widget.id"
                        class="w-48"
                    />
                    <Button
                        variant="outline"
                        size="sm"
                        :disabled="index === 0"
                        :aria-label="'Move ' + widget.id + ' up'"
                        @click="move(index, -1)"
                        >Up</Button
                    >
                    <Button
                        variant="outline"
                        size="sm"
                        :disabled="index === draft.length - 1"
                        :aria-label="'Move ' + widget.id + ' down'"
                        @click="move(index, 1)"
                        >Down</Button
                    >
                </div>
                <div class="sre-actions mt-4">
                    <button
                        type="button"
                        class="sre-button sre-button-dark"
                        @click="save"
                    >
                        Save layout
                    </button>
                    <Button variant="outline" @click="draft = null"
                        >Cancel</Button
                    >
                    <Button
                        variant="ghost"
                        @click="
                            draft = defaults.map((widget) => ({ ...widget }))
                        "
                        >Reset layout</Button
                    >
                </div>
            </section>

            <section
                class="sre-monitor-section"
                aria-labelledby="service-health"
            >
                <h2 id="service-health">Service health</h2>
                <div class="sre-monitor-services">
                    <article
                        v-for="widget in visible"
                        :key="widget.id"
                        class="sre-monitor-box"
                    >
                        <header class="sre-monitor-card-header">
                            <div>
                                <p class="sre-monitor-note">
                                    {{ widget.group }}
                                </p>
                                <h3>{{ widget.title }}</h3>
                            </div>
                            <span
                                class="sre-monitor-state"
                                :data-online="
                                    snapshot?.services[widget.id]?.online
                                "
                            >
                                {{
                                    snapshot?.services[widget.id]?.online
                                        ? 'Reachable'
                                        : snapshot
                                          ? 'Unavailable'
                                          : 'Checking'
                                }}
                            </span>
                        </header>
                        <p class="sre-monitor-note sre-monitor-mono">
                            {{ snapshot?.services[widget.id]?.address }}
                        </p>
                        <p class="mt-1 text-sm">
                            {{ snapshot?.services[widget.id]?.detail }}
                        </p>
                    </article>
                </div>
                <p v-if="visible.length === 0" class="sre-monitor-note">
                    No service cards are visible. Use Edit dashboard to show
                    them.
                </p>
            </section>
        </div>
    </PublicSiteLayout>
</template>
