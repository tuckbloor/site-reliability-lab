import { onMounted, onUnmounted } from 'vue';
import { heartbeat } from '@/routes/presence';

export function useLabPresence(enabled: () => boolean = () => true) {
    let timer: ReturnType<typeof setInterval> | undefined;
    let request: AbortController | undefined;

    async function refresh() {
        if (!enabled() || document.hidden || request) return;
        const csrfCookie = document.cookie
            .split('; ')
            .find((cookie) => cookie.startsWith('XSRF-TOKEN='))
            ?.slice('XSRF-TOKEN='.length);

        if (!csrfCookie) return;

        request = new AbortController();
        const timeout = setTimeout(() => request?.abort(), 4000);

        try {
            await fetch(heartbeat.url(), {
                method: 'POST',
                headers: {
                    'X-XSRF-TOKEN': decodeURIComponent(csrfCookie),
                    Accept: 'application/json',
                },
                signal: request.signal,
            });
        } catch {
            // Presence is optional for anyone browsing the site.
        } finally {
            clearTimeout(timeout);
            request = undefined;
        }
    }

    onMounted(() => {
        if (!enabled()) return;
        void refresh();
        timer = setInterval(refresh, 5000);
        document.addEventListener('visibilitychange', refresh);
    });

    onUnmounted(() => {
        if (timer) clearInterval(timer);
        request?.abort();
        document.removeEventListener('visibilitychange', refresh);
    });
}
