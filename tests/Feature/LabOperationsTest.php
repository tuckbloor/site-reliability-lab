<?php

use App\Models\LabOperation;
use App\Models\User;
use Illuminate\Support\Facades\Cache;

test('lab control is available only to configured operators', function () {
    config(['lab.operator_ids' => '']);
    $this->getJson(route('control.status'))->assertUnauthorized();

    $user = User::factory()->create();
    $this->actingAs($user)->getJson(route('control.status'))->assertForbidden();
    $this->postJson(route('control.store'), ['action' => 'backup', 'current_password' => 'password'])->assertForbidden();

    config(['lab.operator_ids' => (string) $user->id]);
    $this->getJson(route('control.status'))->assertOk()->assertJsonPath('workerOnline', false);
});

test('an operator must confirm their password and can queue only allowlisted actions', function () {
    $user = User::factory()->create();
    config(['lab.operator_ids' => (string) $user->id]);
    Cache::put('sre-lab:operation-worker', true, 15);

    $this->actingAs($user)->postJson(route('control.store'), [
        'action' => 'restart', 'target' => 'redis', 'current_password' => 'incorrect',
    ])->assertUnprocessable()->assertJsonValidationErrors(['target', 'current_password']);

    $this->post(route('control.store'), [
        'action' => 'restart', 'target' => 'web-1', 'current_password' => 'password',
    ])->assertRedirect(route('control.index'));

    $operation = LabOperation::query()->sole();
    expect($operation->action)->toBe('restart')
        ->and($operation->target)->toBe('web-1')
        ->and($operation->getAttribute('status'))->toBe('queued');

    $this->postJson(route('control.store'), [
        'action' => 'backup', 'current_password' => 'password',
    ])->assertUnprocessable()->assertJsonValidationErrors('action');

    $this->getJson(route('control.status'))->assertOk()->assertJsonMissingPath('operations.0.current_password');
});

test('status polling leaves the operation submission limit available', function () {
    $user = User::factory()->create();
    config(['lab.operator_ids' => (string) $user->id]);
    Cache::put('sre-lab:operation-worker', true, 15);
    $this->actingAs($user);

    for ($attempt = 0; $attempt < 8; $attempt++) {
        $this->getJson(route('control.status'))->assertOk();
    }

    $this->post(route('control.store'), [
        'action' => 'deploy',
        'comment' => 'Verify the dashboard release',
        'current_password' => 'password',
    ])->assertRedirect(route('control.index'));

    for ($attempt = 0; $attempt < 4; $attempt++) {
        $this->postJson(route('control.store'), [
            'action' => 'deploy',
            'comment' => 'Verify the dashboard release',
            'current_password' => 'password',
        ])->assertUnprocessable();
    }

    $this->postJson(route('control.store'), [
        'action' => 'deploy',
        'comment' => 'Verify the dashboard release',
        'current_password' => 'password',
    ])->assertTooManyRequests();
    $this->getJson(route('control.status'))->assertOk();
});

test('publishing requires an operator release comment and stores it in the activity log', function () {
    $user = User::factory()->create();
    config(['lab.operator_ids' => (string) $user->id]);
    Cache::put('sre-lab:operation-worker', true, 15);

    $this->actingAs($user)->postJson(route('control.store'), [
        'action' => 'publish_deploy',
        'current_password' => 'password',
    ])->assertUnprocessable()->assertJsonValidationErrors('comment');

    $this->post(route('control.store'), [
        'action' => 'publish_deploy',
        'comment' => 'Improve dashboard release controls',
        'current_password' => 'password',
    ])->assertRedirect(route('control.index'));

    $this->getJson(route('control.status'))->assertOk()
        ->assertJsonPath('operations.0.comment', 'Improve dashboard release controls')
        ->assertJsonPath('operations.0.action', 'publish_deploy')
        ->assertJsonPath('operations.0.github_run_id', null);
});
