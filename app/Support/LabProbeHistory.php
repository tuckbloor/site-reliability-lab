<?php

namespace App\Support;

use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Log;

/**
 * @phpstan-type Sample array{at: int, ok: bool, elapsedMs: int, status: int}
 * @phpstan-type Incident array{openedAt: int, resolvedAt: int|null}
 */
final class LabProbeHistory
{
    private const STATE = 'sre-lab:probe-state';

    private const REPORT = 'sre-lab:probe-report';

    public function record(bool $ok, int $elapsedMs, int $status): void
    {
        $minute = intdiv(now()->getTimestamp(), 60) * 60;

        Cache::lock(self::STATE.':write', 10)->block(3, function () use ($minute, $ok, $elapsedMs, $status): void {
            /** @var array{samples: array<int, Sample>, incidents: list<Incident>} $state */
            $state = Cache::get(self::STATE, ['samples' => [], 'incidents' => []]);

            if (isset($state['samples'][$minute])) {
                return;
            }

            $sample = ['at' => $minute, 'ok' => $ok, 'elapsedMs' => $elapsedMs, 'status' => $status];
            $previous = $state['samples'][$minute - 60] ?? null;
            $samples = array_filter(
                $state['samples'],
                static fn (array $sample): bool => $sample['at'] > $minute - 86400,
            );
            $samples[$minute] = $sample;

            $incidents = $state['incidents'];
            $latest = array_key_last($incidents);
            $open = $latest !== null && $incidents[$latest]['resolvedAt'] === null;
            if ($previous !== null && ! $ok && ! $previous['ok'] && ! $open) {
                $incidents[] = ['openedAt' => $previous['at'], 'resolvedAt' => null];
                Log::warning('SRE Lab incident opened after two consecutive failed readiness probes.');
            } elseif ($latest !== null && $open && $previous !== null && $ok && $previous['ok']) {
                $incidents[$latest]['resolvedAt'] = $minute;
                Log::info('SRE Lab incident resolved after two consecutive successful readiness probes.');
            }
            $incidents = array_slice($incidents, -30);
            Cache::put(self::STATE, ['samples' => $samples, 'incidents' => $incidents], now()->addDays(7));

            $successful = array_filter($samples, static fn (array $sample): bool => $sample['ok']);
            $latencies = array_column($successful, 'elapsedMs');
            sort($latencies, SORT_NUMERIC);
            $count = count($samples);
            $p95 = $latencies === [] ? null : $latencies[(int) ceil(count($latencies) * 0.95) - 1];
            Cache::put(self::REPORT, [
                'latest' => $sample,
                'samples' => $count,
                'successful' => count($successful),
                'expectedSamples' => 1440,
                'availability' => round(count($successful) * 100 / $count, 3),
                'p95Ms' => $p95,
                'incidents' => array_reverse(array_slice($incidents, -8)),
            ], now()->addDays(7));
        });
    }

    /** @return array<string, mixed>|null */
    public function report(): ?array
    {
        $report = Cache::get(self::REPORT);

        return is_array($report) ? $report : null;
    }
}
