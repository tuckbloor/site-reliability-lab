<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Attributes\Fillable;
use Illuminate\Database\Eloquent\Model;

/**
 * @property int $id
 * @property int|null $user_id
 * @property string $action
 * @property string|null $target
 * @property string|null $comment
 */
#[Fillable(['user_id', 'actor', 'action', 'target', 'status', 'summary', 'started_at', 'finished_at', 'comment', 'commit_sha', 'github_run_id'])]
final class LabOperation extends Model
{
    public const SERVER_ACTIONS = ['start', 'stop', 'restart'];

    public const SERVERS = ['web-1', 'web-2', 'web-3', 'web-4', 'lb-1', 'lb-2'];

    public const RELEASE_ACTIONS = ['deploy', 'publish_deploy', 'rollback'];

    public const ACTIONS = [...self::SERVER_ACTIONS, 'rolling_restart', 'backup', 'restore_drill', ...self::RELEASE_ACTIONS];

    /** @return array<string, string> */
    protected function casts(): array
    {
        return ['started_at' => 'datetime', 'finished_at' => 'datetime'];
    }
}
