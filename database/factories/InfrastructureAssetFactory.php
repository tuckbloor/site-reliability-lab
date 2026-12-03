<?php

namespace Database\Factories;

use App\Models\InfrastructureAsset;
use App\Models\User;
use Illuminate\Database\Eloquent\Factories\Factory;

/** @extends Factory<InfrastructureAsset> */
class InfrastructureAssetFactory extends Factory
{
    public function definition(): array
    {
        return [
            'user_id' => User::factory(),
            'name' => fake()->words(3, true),
            'kind' => 'service',
            'environment' => 'local',
        ];
    }
}
