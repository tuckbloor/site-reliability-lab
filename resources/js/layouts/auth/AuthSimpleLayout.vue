<script setup lang="ts">
import { Link } from '@inertiajs/vue3';
import { Activity } from '@lucide/vue';
import { useLabPresence } from '@/composables/useLabPresence';
import { home } from '@/routes';
import '../public-site.css';
import './auth-site.css';

defineProps<{
    title?: string;
    description?: string;
}>();
useLabPresence();
</script>

<template>
    <div class="sre-site sre-auth">
        <header class="sre-auth-header">
            <div class="sre-wrap sre-auth-nav">
                <Link :href="home()" class="sre-brand">
                    <span class="sre-brand-icon">
                        <Activity :size="20" aria-hidden="true" />
                    </span>
                    <span>Site Reliability Lab</span>
                </Link>
                <Link :href="home()" class="sre-auth-home"
                    >Back to the lab</Link
                >
            </div>
        </header>

        <main class="sre-wrap sre-auth-main">
            <section class="sre-auth-form" aria-labelledby="auth-title">
                <header class="sre-auth-heading">
                    <h1 id="auth-title">{{ title }}</h1>
                    <p v-if="description">{{ description }}</p>
                </header>
                <slot />
            </section>

            <div class="sre-auth-visual" aria-hidden="true">
                <img
                    src="/lab-images/network-fibre.jpg"
                    alt=""
                    width="1200"
                    height="800"
                    fetchpriority="high"
                />
            </div>
        </main>
    </div>
</template>
