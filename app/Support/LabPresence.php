<?php

namespace App\Support;

use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Throwable;

/**
 * Recent visitors are shared between replicas through Laravel's Redis cache.
 *
 * @phpstan-type Visitor array{id: string, name: string, signedIn: bool, instance: string, database: string, databaseName: string, seenAt: int}
 */
final class LabPresence
{
    public const WINDOW_SECONDS = 20;

    private const KEY = 'sre-lab-recent-visitors';

    /** @return Visitor */
    public function touch(Request $request): array
    {
        $session = $request->session();
        $token = $session->get('lab_presence_token');

        if (! is_string($token)) {
            $token = Str::random(32);
            $session->put('lab_presence_token', $token);
        }

        $id = substr(hash('sha256', $token), 0, 12);
        $user = $request->user();
        $database = $this->database();

        $visitor = [
            'id' => $id,
            'name' => $user ? Str::limit((string) $user->getAttribute('name'), 100) : 'Guest '.strtoupper(substr($id, 0, 6)),
            'signedIn' => $user !== null,
            'instance' => (string) config('lab.instance'),
            'database' => $database['node'],
            'databaseName' => $database['name'],
            'seenAt' => now()->getTimestamp(),
        ];

        try {
            Cache::lock(self::KEY.':write', 5)->get(function () use ($visitor, $id): void {
                $visitors = $this->active();
                unset($visitors[$id]);
                Cache::put(self::KEY, [$id => $visitor] + array_slice($visitors, 0, 199, true), 60);
            });
        } catch (Throwable) {
            // Presence tracking must not interrupt the website.
        }

        return $visitor;
    }

    /** @return array{available: bool, windowSeconds: int, visitors: list<Visitor>} */
    public function snapshot(): array
    {
        try {
            return [
                'available' => true,
                'windowSeconds' => self::WINDOW_SECONDS,
                'visitors' => array_values($this->active()),
            ];
        } catch (Throwable) {
            return ['available' => false, 'windowSeconds' => self::WINDOW_SECONDS, 'visitors' => []];
        }
    }

    /** @return array<string, Visitor> */
    private function active(): array
    {
        /** @var array<string, Visitor> $visitors */
        $visitors = Cache::get(self::KEY, []);
        $cutoff = now()->getTimestamp() - self::WINDOW_SECONDS;

        return array_filter($visitors, static fn (array $visitor): bool => $visitor['seenAt'] > $cutoff);
    }

    /** @return array{node: string, name: string} */
    private function database(): array
    {
        $connection = DB::connection();
        $driver = $connection->getDriverName();

        if ($driver !== 'mysql') {
            return ['node' => $driver === 'sqlite' ? 'SQLite' : $driver, 'name' => basename($connection->getDatabaseName())];
        }

        try {
            $server = $connection->selectOne('SELECT @@server_id AS node_id, @@port AS node_port, DATABASE() AS database_name');
            if ($server !== null) {
                return ['node' => "MySQL {$server->node_id} · {$server->node_port}", 'name' => (string) $server->database_name];
            }
        } catch (Throwable) {
            // A database outage should appear in the dashboard rather than break it.
        }

        return ['node' => 'MySQL unavailable', 'name' => $connection->getDatabaseName()];
    }
}
