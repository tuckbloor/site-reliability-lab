<?php

namespace App\Http\Controllers;

use App\Http\Requests\QueueLabOperationRequest;
use App\Models\LabOperation;
use Illuminate\Contracts\Cache\LockTimeoutException;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\RedirectResponse;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Str;
use Illuminate\Validation\ValidationException;

final class LabOperationsController
{
    public function status(): JsonResponse
    {
        return response()->json([
            'workerOnline' => Cache::has('sre-lab:operation-worker'),
            'operations' => LabOperation::query()->latest('id')->limit(15)->get([
                'id', 'actor', 'action', 'target', 'status', 'summary', 'comment', 'commit_sha', 'github_run_id', 'created_at', 'started_at', 'finished_at',
            ]),
        ])->header('Cache-Control', 'no-store');
    }

    public function store(QueueLabOperationRequest $request): RedirectResponse
    {
        $data = $request->validated();
        $user = $request->user();

        try {
            Cache::lock('sre-lab:enqueue-operation', 5)->block(2, function () use ($data, $user): void {
                if (! Cache::has('sre-lab:operation-worker')) {
                    throw ValidationException::withMessages(['action' => 'The Windows operator worker is offline.']);
                }

                if (LabOperation::query()->whereIn('status', ['queued', 'running'])->exists()) {
                    throw ValidationException::withMessages(['action' => 'An operation is already queued or running.']);
                }

                LabOperation::query()->create([
                    'user_id' => $user?->getAuthIdentifier(),
                    'actor' => Str::limit((string) $user?->getAttribute('name'), 110),
                    'action' => $data['action'],
                    'target' => $data['target'] ?? null,
                    'comment' => $data['comment'] ?? null,
                    'status' => 'queued',
                ]);
            });
        } catch (LockTimeoutException) {
            throw ValidationException::withMessages(['action' => 'The queue is busy. Try again shortly.']);
        }

        return to_route('control.index');
    }
}
