<?php

use App\Models\User;
use App\Support\LabPresence;

test('a visitor heartbeat records the serving instance and expires after inactivity', function () {
    config(['lab.instance' => 'web-2']);

    $this->post(route('presence.heartbeat'))->assertNoContent();

    $visitor = app(LabPresence::class)->snapshot()['visitors'][0];

    expect($visitor['name'])->toStartWith('Guest ')
        ->and($visitor['signedIn'])->toBeFalse()
        ->and($visitor['instance'])->toBe('web-2')
        ->and($visitor['database'])->toBe('SQLite');

    $this->post(route('presence.heartbeat'))->assertNoContent();
    expect(app(LabPresence::class)->snapshot()['visitors'])->toHaveCount(1);

    $this->travel(LabPresence::WINDOW_SECONDS)->seconds();
    expect(app(LabPresence::class)->snapshot()['visitors'])->toBeEmpty();
});

test('a signed-in heartbeat shows the account name and monitoring data stays private', function () {
    $this->getJson(route('monitoring.status'))->assertUnauthorized();

    $user = User::factory()->create(['name' => 'Lab Operator']);
    $this->actingAs($user)->post(route('presence.heartbeat'))->assertNoContent();

    $visitor = app(LabPresence::class)->snapshot()['visitors'][0];

    expect($visitor['name'])->toBe('Lab Operator')
        ->and($visitor['signedIn'])->toBeTrue();
});
