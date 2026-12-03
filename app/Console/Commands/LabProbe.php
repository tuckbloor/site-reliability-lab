<?php

namespace App\Console\Commands;

use App\Support\LabProbeHistory;
use Illuminate\Console\Command;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Support\Facades\Http;

final class LabProbe extends Command
{
    protected $signature = 'lab:probe';

    protected $description = 'Record one independent readiness sample through the lab gateway';

    public function handle(LabProbeHistory $history): int
    {
        $started = hrtime(true);
        $status = 0;
        $ready = false;

        try {
            $response = Http::connectTimeout(2)->timeout(5)->withoutRedirecting()
                ->get((string) config('lab.probe_url'));
            $status = $response->status();
            $ready = $response->ok() && $response->json('ready') === true;
        } catch (ConnectionException) {
            // A connection failure is an availability sample.
        }

        $elapsed = (int) round((hrtime(true) - $started) / 1_000_000);
        $history->record($ready, $elapsed, $status);
        $this->line(($ready ? 'Ready' : 'Unavailable')." · HTTP {$status} · {$elapsed} ms");

        return self::SUCCESS;
    }
}
