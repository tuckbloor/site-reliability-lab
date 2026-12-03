<script setup lang="ts">
import { Head, Link } from '@inertiajs/vue3';
import PublicSiteLayout from '@/layouts/PublicSiteLayout.vue';
import { architecture, exercises, operations, status } from '@/routes';
</script>

<template>
    <Head title="Site Reliability Lab">
        <meta
            name="description"
            content="Explore a working Laravel reliability lab and practise web failover, shared sessions, replication, and operational checks."
        />
    </Head>

    <PublicSiteLayout>
        <section class="sre-hero">
            <div class="sre-wrap sre-hero-grid">
                <div class="sre-hero-copy">
                    <p class="sre-eyebrow">A practical SRE lab</p>
                    <h1>Keep the site running.</h1>
                    <p>
                        Follow a request through a real Laravel deployment. See
                        what happens when a server goes down, and verify what
                        the visitor experiences.
                    </p>
                    <div class="sre-actions">
                        <Link
                            class="sre-button sre-button-orange"
                            :href="exercises()"
                            >Explore the exercises</Link
                        >
                        <Link
                            class="sre-button sre-button-outline"
                            :href="architecture()"
                            >See the architecture</Link
                        >
                    </div>
                </div>
                <img
                    src="/lab-images/server-aisle.jpg"
                    alt="A dark server rack aisle lit by an orange aisle marker"
                    width="1200"
                    height="800"
                    fetchpriority="high"
                />
            </div>
        </section>

        <section class="sre-topology" aria-label="Lab topology">
            <dl class="sre-wrap sre-topology-grid">
                <div>
                    <dt>Laravel application</dt>
                    <dd>1</dd>
                </div>
                <div>
                    <dt>Docker web replicas</dt>
                    <dd>4</dd>
                </div>
                <div>
                    <dt>HAProxy load balancers</dt>
                    <dd>2</dd>
                </div>
                <div>
                    <dt>Kubernetes fallback pods</dt>
                    <dd>4</dd>
                </div>
                <div>
                    <dt>MAMP MySQL instances</dt>
                    <dd>4</dd>
                </div>
            </dl>
        </section>

        <section class="sre-wrap sre-section">
            <header class="sre-section-heading">
                <h2>Start with a request.</h2>
                <p>
                    Trace the dependencies, run a controlled exercise, and
                    compare the result with what the site’s user actually saw.
                </p>
            </header>
            <div class="sre-feature-grid">
                <article class="sre-feature">
                    <img
                        src="/lab-images/network-fibre.jpg"
                        alt="Orange fibre cables connected to a network switch"
                        width="1200"
                        height="800"
                        loading="lazy"
                    />
                    <div>
                        <h3>Follow the traffic</h3>
                        <p>
                            See how the gateway, HAProxy, Laravel replicas and
                            shared services fit together.
                        </p>
                        <Link class="sre-text-link" :href="architecture()"
                            >Read the architecture</Link
                        >
                    </div>
                </article>
                <article class="sre-feature">
                    <img
                        src="/lab-images/lab-workbench.jpg"
                        alt="A laptop and network hardware on a lab workbench"
                        width="1200"
                        height="800"
                        loading="lazy"
                    />
                    <div>
                        <h3>Rehearse a failure</h3>
                        <p>
                            Check what happens to an active session when traffic
                            moves from Docker to Kubernetes.
                        </p>
                        <Link class="sre-text-link" :href="exercises()"
                            >Open the exercise guide</Link
                        >
                    </div>
                </article>
            </div>
        </section>

        <section class="sre-next">
            <div class="sre-wrap sre-next-inner">
                <div>
                    <h2>Operating the lab?</h2>
                    <p>
                        Check the website endpoint or find the commands to
                        inspect each layer.
                    </p>
                </div>
                <div class="sre-actions">
                    <Link class="sre-button sre-button-dark" :href="status()"
                        >Check status</Link
                    >
                    <Link class="sre-text-link" :href="operations()"
                        >Read the runbook</Link
                    >
                </div>
            </div>
        </section>
    </PublicSiteLayout>
</template>
