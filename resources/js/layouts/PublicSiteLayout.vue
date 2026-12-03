<script setup lang="ts">
import { Link, usePage } from '@inertiajs/vue3';
import { Activity } from '@lucide/vue';
import { useLabPresence } from '@/composables/useLabPresence';
import {
    architecture,
    dashboard,
    exercises,
    home,
    login,
    logout,
    operations,
    register,
    status,
} from '@/routes';
import { index as control } from '@/routes/control';
import { edit } from '@/routes/profile';
import './public-site.css';

const props = withDefaults(defineProps<{ trackPresence?: boolean }>(), {
    trackPresence: true,
});
const page = usePage();
const links = [
    { label: 'Architecture', href: architecture.url() },
    { label: 'Exercises', href: exercises.url() },
    { label: 'Runbook', href: operations.url() },
    { label: 'Status', href: status.url() },
];

useLabPresence(() => props.trackPresence);
</script>

<template>
    <div class="sre-site">
        <a class="sre-skip" href="#site-content">Skip to content</a>
        <header class="sre-header">
            <div class="sre-wrap sre-nav">
                <Link :href="home()" class="sre-brand">
                    <span class="sre-brand-icon"
                        ><Activity :size="20" aria-hidden="true"
                    /></span>
                    <span>Site Reliability Lab</span>
                </Link>
                <nav aria-label="Main navigation">
                    <Link
                        v-for="item in links"
                        :key="item.href"
                        :href="item.href"
                        :aria-current="
                            page.url.split('?')[0] === item.href
                                ? 'page'
                                : undefined
                        "
                        >{{ item.label }}</Link
                    >
                </nav>
                <div class="sre-account-nav" aria-label="Account navigation">
                    <template v-if="page.props.auth.user">
                        <Link
                            class="sre-button sre-button-dark"
                            :href="dashboard()"
                            :aria-current="
                                page.url.split('?')[0] === dashboard.url()
                                    ? 'page'
                                    : undefined
                            "
                            >Dashboard</Link
                        >
                        <Link
                            v-if="page.props.auth.canOperateLab"
                            class="sre-account-login"
                            :href="control()"
                            :aria-current="
                                page.url.split('?')[0] === control.url()
                                    ? 'page'
                                    : undefined
                            "
                            >Lab control</Link
                        >
                        <details class="sre-account-menu">
                            <summary
                                :aria-label="
                                    'Account menu for ' +
                                    page.props.auth.user.name
                                "
                            >
                                {{ page.props.auth.user.name }}
                            </summary>
                            <div class="sre-account-popover">
                                <Link :href="edit()">Settings</Link>
                                <Link :href="logout()" as="button"
                                    >Log out</Link
                                >
                            </div>
                        </details>
                    </template>
                    <template v-else>
                        <Link class="sre-account-login" :href="login()"
                            >Log in</Link
                        >
                        <Link
                            class="sre-button sre-button-dark"
                            :href="register()"
                            >Register</Link
                        >
                    </template>
                </div>
            </div>
        </header>

        <main id="site-content"><slot /></main>

        <footer class="sre-footer">
            <div class="sre-wrap sre-footer-inner">
                <Link :href="home()" class="sre-brand"
                    ><Activity :size="19" aria-hidden="true" /> Site Reliability
                    Lab</Link
                >
                <nav aria-label="Footer navigation">
                    <Link
                        v-for="item in links"
                        :key="item.href"
                        :href="item.href"
                        >{{ item.label }}</Link
                    >
                </nav>
            </div>
        </footer>
    </div>
</template>
