<script setup lang="ts">
import { Head, Link, router, useForm } from '@inertiajs/vue3';
import { computed, ref } from 'vue';
import InputError from '@/components/InputError.vue';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { dashboard } from '@/routes';
import { destroy, store, update } from '@/routes/inventory';

type Asset = {
    id: number;
    name: string;
    kind: string;
    environment: string;
    location: string | null;
    listener_port: number | null;
    backends: string[] | null;
};

const props = defineProps<{
    assets: {
        data: Asset[];
        total: number;
        prev_page_url: string | null;
        next_page_url: string | null;
    };
    kinds: string[];
    environments: string[];
}>();

defineOptions({
    layout: { breadcrumbs: [{ title: 'Dashboard', href: dashboard() }] },
});

const editing = ref<number | null>(null);
const removing = ref<number | null>(null);
const form = useForm({
    name: '',
    kind: props.kinds[0] ?? '',
    environment: props.environments[0] ?? '',
    location: '',
    listener_port: '' as number | string,
    backends: '',
});
const formTitle = computed(() =>
    editing.value === null ? 'Add asset' : 'Edit asset',
);

const backendError = computed(
    () =>
        Object.entries(form.errors).find(
            ([key]) => key === 'backends' || key.startsWith('backends.'),
        )?.[1],
);

form.transform(({ backends, ...data }) => ({
    ...data,
    backends: backends
        .split(/\r?\n/)
        .map((backend) => backend.trim())
        .filter(Boolean),
}));

function reset() {
    editing.value = null;
    form.reset();
    form.clearErrors();
}

function edit(asset: Asset) {
    form.clearErrors();
    editing.value = asset.id;
    form.name = asset.name;
    form.kind = asset.kind;
    form.environment = asset.environment;
    form.location = asset.location ?? '';
    form.listener_port = asset.listener_port ?? '';
    form.backends = asset.backends?.join('\n') ?? '';
}

function save() {
    const options = { onSuccess: reset, preserveScroll: true };
    if (editing.value === null) {
        form.post(store.url(), options);
        return;
    }

    form.patch(update.url(editing.value), options);
}

function remove(asset: Asset) {
    if (!window.confirm(`Remove ${asset.name} from your inventory?`)) {
        return;
    }

    removing.value = asset.id;
    router.delete(destroy.url(asset.id), {
        preserveScroll: true,
        onSuccess: () => {
            if (editing.value === asset.id) {
                reset();
            }
        },
        onFinish: () => {
            removing.value = null;
        },
    });
}
</script>

<template>
    <Head title="Infrastructure inventory" />

    <main class="mx-auto flex w-full max-w-6xl flex-col gap-6 p-4 sm:p-8">
        <header>
            <h1 class="text-2xl font-semibold tracking-tight">
                Infrastructure inventory
            </h1>
            <p class="mt-1 text-sm text-muted-foreground">
                {{ assets.total }}
                {{ assets.total === 1 ? 'asset' : 'assets' }} in your inventory
            </p>
        </header>

        <div class="grid items-start gap-6 lg:grid-cols-[minmax(0,1fr)_18rem]">
            <section
                aria-label="Assets"
                class="overflow-x-auto rounded-xl border"
            >
                <p
                    v-if="assets.data.length === 0"
                    class="p-6 text-sm text-muted-foreground"
                >
                    Add a service, host, database, or cluster to get started.
                </p>
                <table v-else class="w-full text-left text-sm">
                    <thead class="bg-muted/50 text-muted-foreground">
                        <tr>
                            <th scope="col" class="p-3 font-medium">Asset</th>
                            <th scope="col" class="p-3 font-medium">Type</th>
                            <th scope="col" class="p-3 font-medium">
                                Environment
                            </th>
                            <th scope="col" class="p-3 text-right font-medium">
                                Actions
                            </th>
                        </tr>
                    </thead>
                    <tbody>
                        <tr
                            v-for="asset in assets.data"
                            :key="asset.id"
                            class="border-t"
                        >
                            <th scope="row" class="p-3 font-medium">
                                <span class="break-all">{{ asset.name }}</span>
                                <span
                                    v-if="asset.location"
                                    class="mt-0.5 block text-xs font-normal break-all text-muted-foreground"
                                    >{{ asset.location }}</span
                                >
                                <span
                                    v-if="asset.listener_port"
                                    class="block text-xs font-normal text-muted-foreground"
                                >
                                    Port {{ asset.listener_port }} ·
                                    {{ asset.backends?.length ?? 0 }} backend(s)
                                </span>
                            </th>
                            <td class="p-3 capitalize">{{ asset.kind }}</td>
                            <td class="p-3 capitalize">
                                {{ asset.environment }}
                            </td>
                            <td class="p-3 text-right whitespace-nowrap">
                                <Button
                                    type="button"
                                    size="sm"
                                    variant="ghost"
                                    :disabled="
                                        form.processing || removing !== null
                                    "
                                    @click="edit(asset)"
                                    >Edit</Button
                                >
                                <Button
                                    type="button"
                                    size="sm"
                                    variant="ghost"
                                    :disabled="
                                        form.processing || removing !== null
                                    "
                                    @click="remove(asset)"
                                    >Remove</Button
                                >
                            </td>
                        </tr>
                    </tbody>
                </table>

                <nav
                    v-if="assets.prev_page_url || assets.next_page_url"
                    aria-label="Inventory pages"
                    class="flex gap-4 border-t p-3 text-sm"
                >
                    <Link
                        v-if="assets.prev_page_url"
                        :href="assets.prev_page_url"
                        class="underline"
                        >Previous</Link
                    >
                    <Link
                        v-if="assets.next_page_url"
                        :href="assets.next_page_url"
                        class="underline"
                        >Next</Link
                    >
                </nav>
            </section>

            <form
                class="grid gap-4 rounded-xl border p-5"
                @submit.prevent="save"
            >
                <h2 class="font-semibold">{{ formTitle }}</h2>
                <div class="grid gap-2">
                    <label for="asset-name" class="text-sm font-medium"
                        >Name</label
                    >
                    <Input
                        id="asset-name"
                        v-model="form.name"
                        required
                        maxlength="120"
                    />
                    <InputError :message="form.errors.name" />
                </div>
                <div class="grid gap-2">
                    <label for="asset-kind" class="text-sm font-medium"
                        >Type</label
                    >
                    <select
                        id="asset-kind"
                        v-model="form.kind"
                        class="h-9 rounded-md border bg-background px-3 text-sm capitalize"
                    >
                        <option v-for="kind in kinds" :key="kind" :value="kind">
                            {{ kind }}
                        </option>
                    </select>
                    <InputError :message="form.errors.kind" />
                </div>
                <div class="grid gap-2">
                    <label for="asset-environment" class="text-sm font-medium"
                        >Environment</label
                    >
                    <select
                        id="asset-environment"
                        v-model="form.environment"
                        class="h-9 rounded-md border bg-background px-3 text-sm capitalize"
                    >
                        <option
                            v-for="environment in environments"
                            :key="environment"
                            :value="environment"
                        >
                            {{ environment }}
                        </option>
                    </select>
                    <InputError :message="form.errors.environment" />
                </div>
                <div class="grid gap-2">
                    <label for="asset-location" class="text-sm font-medium"
                        >Location (optional)</label
                    >
                    <Input
                        id="asset-location"
                        v-model="form.location"
                        maxlength="255"
                        placeholder="Region or hostname"
                    />
                    <InputError :message="form.errors.location" />
                </div>
                <fieldset
                    v-if="form.kind === 'load balancer'"
                    class="grid gap-3"
                >
                    <legend class="mb-2 text-sm font-semibold">
                        Load balancer configuration
                    </legend>
                    <label for="listener-port" class="text-sm font-medium"
                        >Listener port</label
                    >
                    <Input
                        id="listener-port"
                        v-model="form.listener_port"
                        type="number"
                        min="1"
                        max="65535"
                        required
                        placeholder="8080"
                    />
                    <InputError :message="form.errors.listener_port" />
                    <label for="backend-targets" class="text-sm font-medium"
                        >Backend URLs (one per line)</label
                    >
                    <textarea
                        id="backend-targets"
                        v-model="form.backends"
                        rows="3"
                        required
                        placeholder="http://web-1:8080"
                        class="rounded-md border bg-background px-3 py-2 text-sm"
                    />
                    <InputError :message="backendError" />
                </fieldset>
                <div class="flex gap-2">
                    <Button
                        type="submit"
                        :disabled="form.processing || removing !== null"
                        >{{
                            editing === null ? 'Add asset' : 'Save changes'
                        }}</Button
                    >
                    <Button
                        v-if="editing !== null"
                        type="button"
                        variant="outline"
                        :disabled="form.processing"
                        @click="reset"
                        >Cancel</Button
                    >
                </div>
            </form>
        </div>
    </main>
</template>
