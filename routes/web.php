<?php

use App\Http\Controllers\InfrastructureAssetController;
use App\Http\Controllers\LabHeartbeatController;
use App\Http\Controllers\LabMonitoringController;
use App\Http\Controllers\LabOperationsController;
use Illuminate\Support\Facades\Route;

Route::inertia('/', 'Public/Home')->name('home');
Route::inertia('architecture', 'Public/Guide', ['guide' => 'architecture'])->name('architecture');
Route::inertia('exercises', 'Public/Guide', ['guide' => 'exercises'])->name('exercises');
Route::inertia('runbook', 'Public/Guide', ['guide' => 'operations'])->name('operations');
Route::inertia('status', 'Public/Guide', ['guide' => 'status'])->name('status');
Route::post('presence/heartbeat', LabHeartbeatController::class)->middleware('throttle:lab-presence-poll')->name('presence.heartbeat');

Route::middleware(['auth', 'verified'])->group(function () {
    Route::inertia('dashboard', 'Dashboard')->name('dashboard');
    Route::prefix('control')->name('control.')->middleware('can:operate-lab')->group(function () {
        Route::inertia('/', 'Control')->name('index');
        Route::get('status', [LabOperationsController::class, 'status'])->middleware('throttle:lab-control-poll')->name('status');
        Route::post('/', [LabOperationsController::class, 'store'])->middleware('throttle:lab-operation-submit')->name('store');
    });
    Route::get('monitoring/status', LabMonitoringController::class)->middleware('throttle:lab-monitoring-poll')->name('monitoring.status');
    Route::get('inventory', [InfrastructureAssetController::class, 'index'])->name('inventory.index');
    Route::post('inventory', [InfrastructureAssetController::class, 'store'])->name('inventory.store');
    Route::patch('inventory/{asset}', [InfrastructureAssetController::class, 'update'])->whereNumber('asset')->name('inventory.update');
    Route::delete('inventory/{asset}', [InfrastructureAssetController::class, 'destroy'])->whereNumber('asset')->name('inventory.destroy');
});

require __DIR__.'/settings.php';
