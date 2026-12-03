<?php

namespace App\Http\Controllers;

use App\Support\LabPresence;
use App\Support\LabProbeHistory;
use Illuminate\Http\Client\Pool;
use Illuminate\Http\Client\Response;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Redis;
use PDO;
use Throwable;

class LabMonitoringController extends Controller
{
    public function __invoke(Request $request, LabPresence $presence, LabProbeHistory $history): JsonResponse
    {
        $visitor = $presence->touch($request);
        $host = (string) config('lab.monitor_host');
        $http = [
            'web-1' => 38181,
            'web-2' => 38182,
            'web-3' => 38183,
            'web-4' => 38184,
            'lb-1' => 38081,
            'lb-2' => 38082,
        ];

        $results = Http::pool(fn (Pool $pool): array => array_map(
            fn (string $id, int $port) => $pool->as($id)->connectTimeout(0.5)->timeout(1)
                ->withoutRedirecting()->get("http://{$host}:{$port}/up"),
            array_keys($http),
            array_values($http),
        ));

        $services = [];
        foreach ($http as $id => $port) {
            $response = $results[$id];
            $backend = $response instanceof Response ? $response->header('X-Lab-Instance') : '';
            $online = $response instanceof Response && $response->ok()
                && preg_match('/^web-[1-4]$/', $backend) === 1;

            $services[$id] = [
                'online' => $online,
                'detail' => $online ? "HTTP 200 · served by {$backend}" : 'HTTP health check failed',
                'address' => "127.0.0.1:{$port}",
            ];
        }

        foreach (range(1, 4) as $node) {
            $port = 33100 + $node;
            $services["mysql-{$node}"] = $this->mysqlStatus($host, $port);
        }

        $redisOnline = false;
        $redisDetail = 'Redis writer unavailable';

        try {
            $info = Redis::connection()->info('replication');
            $replication = is_array($info) && isset($info['Replication']) ? $info['Replication'] : [];
            $replicas = (int) ($replication['connected_slaves'] ?? 0);
            $redisOnline = ($replication['role'] ?? null) === 'master' && $replicas >= 1;
            $redisDetail = $redisOnline
                ? "Writable Redis primary · {$replicas} connected replica(s)"
                : 'Redis writer or replication coverage unavailable';
        } catch (Throwable) {
            // The observer and dashboard report the routed writer as unavailable.
        }

        $services['redis'] = [
            'online' => $redisOnline,
            'detail' => $redisDetail,
            'address' => '127.0.0.1:36379',
        ];

        return response()->json([
            'checkedAt' => now()->toIso8601String(),
            'services' => $services,
            'visitor' => $visitor,
            'presence' => $presence->snapshot(),
            'sessionDriver' => config('session.driver'),
            'reliability' => $history->report(),
        ])
            ->header('Cache-Control', 'no-store');
    }

    /** @return array{online: bool, detail: string, address: string} */
    private function mysqlStatus(string $host, int $port): array
    {
        $address = "127.0.0.1:{$port}";
        $passwordFile = (string) config('lab.monitor_password_file');
        $online = false;
        $detail = 'MySQL monitor credentials unavailable';

        if (is_readable($passwordFile)) {
            try {
                $connection = new PDO(
                    "mysql:host={$host};port={$port}",
                    'sre_monitor',
                    trim((string) file_get_contents($passwordFile)),
                    [PDO::ATTR_TIMEOUT => 1],
                );

                $roleQuery = $connection->query('SELECT @@global.super_read_only');
                $role = $roleQuery ? $roleQuery->fetchColumn() : false;
                if ($port === 33101) {
                    $online = (string) $role === '0';
                    $detail = $online ? 'Primary · accepting writes' : 'Primary is read-only';
                } else {
                    $replicaQuery = $connection->query('SHOW SLAVE STATUS');
                    $replica = $replicaQuery ? $replicaQuery->fetch(PDO::FETCH_ASSOC) : false;
                    $online = (string) $role === '1' && is_array($replica)
                        && ($replica['Master_Host'] ?? null) === '127.0.0.1'
                        && (int) ($replica['Master_Port'] ?? 0) === 33101
                        && ($replica['Slave_IO_Running'] ?? null) === 'Yes'
                        && ($replica['Slave_SQL_Running'] ?? null) === 'Yes';

                    $detail = $online ? 'Read-only replica · replication running' : 'Replica replication or read-only check failed';
                }
            } catch (Throwable) {
                $detail = 'MySQL connection or status query failed';
            }
        }

        return ['online' => $online, 'detail' => $detail, 'address' => $address];
    }
}
