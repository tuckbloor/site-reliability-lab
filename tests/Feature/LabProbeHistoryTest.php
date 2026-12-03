<?php

use App\Support\LabProbeHistory;
use Illuminate\Support\Facades\Http;

test('probes sample once per minute and open and resolve an incident after two consecutive results', function () {
    $history = app(LabProbeHistory::class);

    $history->record(false, 15, 503);
    $history->record(true, 10, 200);
    expect($history->report()['samples'])->toBe(1)
        ->and($history->report()['incidents'])->toBeEmpty();

    $this->travel(1)->minutes();
    $history->record(false, 18, 503);
    expect($history->report()['incidents'][0]['resolvedAt'])->toBeNull();

    $this->travel(1)->minutes();
    $history->record(true, 22, 200);
    expect($history->report()['incidents'][0]['resolvedAt'])->toBeNull();

    $this->travel(1)->minutes();
    $history->record(true, 42, 200);

    $report = $history->report();
    expect($report['samples'])->toBe(4)
        ->and($report['availability'])->toEqual(50)
        ->and($report['p95Ms'])->toBe(42)
        ->and($report['incidents'][0]['resolvedAt'])->toBeInt();
});

test('a gateway response must return the readiness payload to pass', function () {
    Http::fake(['*' => Http::response(['ready' => false], 200)]);

    $this->artisan('lab:probe')->assertSuccessful();

    expect(app(LabProbeHistory::class)->report()['latest']['ok'])->toBeFalse();
});
