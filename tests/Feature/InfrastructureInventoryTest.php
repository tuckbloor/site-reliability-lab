<?php

use App\Models\InfrastructureAsset;
use App\Models\User;
use Inertia\Testing\AssertableInertia as Assert;

test('the dashboard lists only assets owned by the signed-in user', function () {
    $user = User::factory()->create();
    $owned = InfrastructureAsset::factory()->for($user)->create();
    InfrastructureAsset::factory()->create();

    $this->actingAs($user)->get(route('inventory.index'))
        ->assertInertia(fn (Assert $page) => $page
            ->component('Inventory')
            ->has('assets.data', 1)
            ->where('assets.data.0.id', $owned->id));
});

test('a user can add, edit, and remove an inventory asset', function () {
    $user = User::factory()->create();
    $this->actingAs($user)->post(route('inventory.store'), [
        'name' => 'Lab database',
        'kind' => 'database',
        'environment' => 'local',
    ])->assertRedirect(route('inventory.index'));

    $asset = $user->infrastructureAssets()->sole();
    expect($asset->name)->toBe('Lab database');

    $this->patch(route('inventory.update', $asset), [
        'name' => 'Staging database',
        'kind' => 'database',
        'environment' => 'staging',
        'location' => 'eu-west-2',
    ])->assertRedirect(route('inventory.index'));
    $this->assertDatabaseHas('infrastructure_assets', [
        'id' => $asset->id,
        'environment' => 'staging',
        'location' => 'eu-west-2',
    ]);

    $this->delete(route('inventory.destroy', $asset))->assertRedirect(route('inventory.index'));
    $this->assertModelMissing($asset);
});

test('inventory rejects invalid input and hides other users’ assets', function () {
    $otherAsset = InfrastructureAsset::factory()->create();
    $this->post(route('inventory.store'))->assertRedirect(route('login'));

    $this->actingAs(User::factory()->create())->post(route('inventory.store'), [
        'kind' => 'unknown',
        'environment' => 'unknown',
    ])->assertSessionHasErrors(['name', 'kind', 'environment']);

    $this->patch(route('inventory.update', $otherAsset), [
        'name' => 'Unowned asset',
        'kind' => 'host',
        'environment' => 'local',
    ])->assertNotFound();
    $this->delete(route('inventory.destroy', $otherAsset))->assertNotFound();
});

test('load balancer configuration is saved and cleared when the asset changes type', function () {
    $user = User::factory()->create();
    $this->actingAs($user)->post(route('inventory.store'), [
        'name' => 'Lab proxy',
        'kind' => 'load balancer',
        'environment' => 'local',
        'listener_port' => 8080,
        'backends' => ['http://127.0.0.1:8081', 'http://127.0.0.1:8082'],
    ])->assertRedirect(route('inventory.index'));

    $asset = $user->infrastructureAssets()->sole();

    $this->get(route('inventory.index'))->assertInertia(fn (Assert $page) => $page
        ->where('assets.data.0.listener_port', 8080)
        ->where('assets.data.0.backends', ['http://127.0.0.1:8081', 'http://127.0.0.1:8082']));

    $this->patch(route('inventory.update', $asset), [
        'name' => 'Lab service',
        'kind' => 'service',
        'environment' => 'local',
    ])->assertRedirect(route('inventory.index'));

    $this->assertDatabaseHas('infrastructure_assets', [
        'id' => $asset->id,
        'listener_port' => null,
        'backends' => null,
    ]);
});

test('load balancers require a valid port and HTTP backends', function () {
    $this->actingAs(User::factory()->create());
    $asset = ['name' => 'Lab proxy', 'kind' => 'load balancer', 'environment' => 'local'];

    $this->post(route('inventory.store'), $asset)
        ->assertSessionHasErrors(['listener_port', 'backends']);

    $this->post(route('inventory.store'), $asset + [
        'listener_port' => 65536,
        'backends' => ['file:///tmp/backend'],
    ])->assertSessionHasErrors(['listener_port', 'backends.0']);

    $this->assertDatabaseCount('infrastructure_assets', 0);
});
