<?php

namespace App\Models;

use Database\Factories\InfrastructureAssetFactory;
use Illuminate\Database\Eloquent\Attributes\Fillable;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

#[Fillable(['name', 'kind', 'environment', 'location', 'listener_port', 'backends'])]
class InfrastructureAsset extends Model
{
    /** @use HasFactory<InfrastructureAssetFactory> */
    use HasFactory;

    public const KINDS = ['service', 'host', 'database', 'cluster', 'load balancer', 'other'];

    public const ENVIRONMENTS = ['local', 'development', 'staging', 'production'];

    /** @return array<string, string> */
    protected function casts(): array
    {
        return [
            'listener_port' => 'integer',
            'backends' => 'array',
        ];
    }

    /** @return BelongsTo<User, $this> */
    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }
}
