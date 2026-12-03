<?php

namespace App\Console\Commands;

use App\Models\LabOperation;
use App\Models\User;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Gate;
use Illuminate\Support\Facades\Log;
use Symfony\Component\Process\Process;
use Throwable;

final class WorkLabOperations extends Command
{
    protected $signature = 'lab:work-operations {--once}';

    protected $description = 'Run approved lab operations from the Windows host';

    public function handle(): int
    {
        if (PHP_OS_FAMILY !== 'Windows') {
            $this->error('The operation worker runs only on the Windows lab host.');

            return self::FAILURE;
        }

        $lock = fopen(base_path('infrastructure/local/lab-operation-worker.lock'), 'c');
        if ($lock === false || ! flock($lock, LOCK_EX | LOCK_NB)) {
            if (is_resource($lock)) {
                fclose($lock);
            }
            $this->error('The Windows operation worker is already running.');

            return self::FAILURE;
        }

        try {
            LabOperation::query()->where('status', 'running')->update([
                'status' => 'failed',
                'summary' => 'Worker interrupted. Inspect the current lab state before retrying.',
                'finished_at' => now(),
            ]);

            do {
                try {
                    $this->heartbeat();
                    $operation = LabOperation::query()->where('status', 'queued')->oldest('id')->first();
                    if ($operation instanceof LabOperation) {
                        $this->runOperation($operation);
                    }
                } catch (Throwable $exception) {
                    Log::warning('Lab operation worker could not poll.', ['type' => $exception::class]);
                }

                if ($this->option('once')) {
                    return self::SUCCESS;
                }

                sleep(3);
            } while (true);
        } finally {
            try {
                Cache::forget('sre-lab:operation-worker');
            } catch (Throwable) {
                // The heartbeat expires if Redis is unavailable.
            }
            fclose($lock);
        }
    }

    private function runOperation(LabOperation $operation): void
    {
        $actor = User::query()->find($operation->user_id);
        if (! $actor instanceof User || Gate::forUser($actor)->denies('operate-lab')) {
            $operation->update(['status' => 'failed', 'summary' => 'Operator access is no longer active.', 'finished_at' => now()]);

            return;
        }

        if ($operation->created_at?->lt(now()->subMinutes(10))) {
            $operation->update(['status' => 'failed', 'summary' => 'The queued request expired before it could run.', 'finished_at' => now()]);

            return;
        }

        $operation->update(['status' => 'running', 'started_at' => now()]);
        $status = 'failed';
        $summary = 'Operation failed. Check the Windows worker log for details.';
        $log = storage_path("logs/lab-operation-{$operation->id}.log");
        $release = [];

        try {
            $arguments = $this->operationArguments($operation);
            $shell = (string) config('lab.powershell');
            $process = new Process(
                [$shell, '-NoProfile', '-NonInteractive', '-File', ...$arguments],
                base_path(),
                ['LAB_RELEASE_COMMENT' => $operation->comment ?? false],
                timeout: 900,
            );
            $process->start(static function (string $type, string $buffer) use ($log): void {
                file_put_contents($log, $buffer, FILE_APPEND | LOCK_EX);
            });

            while ($process->isRunning()) {
                try {
                    $this->heartbeat();
                } catch (Throwable) {
                    // An operation can continue if the heartbeat store is temporarily unavailable.
                }
                if ($operation->action === 'publish_deploy') {
                    $progress = $this->releaseProgress($process->getOutput());
                    if ($progress !== $release) {
                        $release = $progress;
                        $operation->update([
                            ...$release,
                            'summary' => isset($release['github_run_id']) ? 'GitHub CI started. Deployment waits for it to pass.' : 'Commit published. Waiting for GitHub CI.',
                        ]);
                    }
                }

                $process->checkTimeout();
                sleep(3);
            }

            $output = $process->getOutput();
            if ($operation->action === 'publish_deploy') {
                $release = $this->releaseProgress($output);
                if (preg_match('/^Release result: ([a-zA-Z0-9 .;]{1,200})\r?$/m', $output, $reason)) {
                    $summary = $reason[1];
                }
            }
            if ($process->isSuccessful()) {
                $status = 'succeeded';
                $summary = $this->successSummary($operation, $output);
            }
        } catch (Throwable $exception) {
            Log::warning('Lab operation failed.', ['id' => $operation->id, 'type' => $exception::class]);
        }

        $operation->update([...$release, 'status' => $status, 'summary' => $summary, 'finished_at' => now()]);
    }

    /** @return list<string> */
    private function operationArguments(LabOperation $operation): array
    {
        if (in_array($operation->action, LabOperation::SERVER_ACTIONS, true)) {
            if (! in_array($operation->target, LabOperation::SERVERS, true)) {
                throw new \InvalidArgumentException('Invalid server target.');
            }

            return [base_path('ops/control-lab-servers.ps1'), '-Action', $operation->action, '-Target', (string) $operation->target];
        }

        return match ($operation->action) {
            'rolling_restart' => [base_path('ops/control-lab-servers.ps1'), '-Action', 'rolling_restart'],
            'backup' => [base_path('ops/verify-mysql-backup.ps1'), '-BackupOnly'],
            'restore_drill' => [base_path('ops/verify-mysql-backup.ps1'), '-RestoreLatest'],
            'deploy' => [base_path('ops/release-lab.ps1')],
            'publish_deploy' => [base_path('ops/publish-lab-release.ps1')],
            'rollback' => [base_path('ops/release-lab.ps1'), '-Rollback'],
            default => throw new \InvalidArgumentException('Unsupported operation.'),
        };
    }

    /** @return array{commit_sha?: string, github_run_id?: string} */
    private function releaseProgress(string $output): array
    {
        $release = [];
        if (preg_match('/^Published commit ([a-f0-9]{40})\r?$/m', $output, $commit)) {
            $release['commit_sha'] = $commit[1];
        }
        if (preg_match('/^GitHub CI run (\d+)\r?$/m', $output, $run)) {
            $release['github_run_id'] = $run[1];
        }

        return $release;
    }

    private function successSummary(LabOperation $operation, string $output): string
    {
        if (in_array($operation->action, ['backup', 'restore_drill'], true)
            && preg_match('/"backupId":\s*"([0-9]{8}-[0-9]{6}-[a-f0-9]{6})"/', $output, $id)) {
            return $operation->action === 'backup'
                ? "Backup {$id[1]} written and checksummed."
                : "Backup {$id[1]} restored and verified in isolation.";
        }

        if (preg_match('/Verified lab release ([a-f0-9]{16})/', $output, $release)) {
            return "Release {$release[1]} verified through the gateway.";
        }

        return 'Operation completed and passed its readiness checks.';
    }

    private function heartbeat(): void
    {
        Cache::put('sre-lab:operation-worker', true, 15);
    }
}
