<?php

use App\Models\User;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Route;

Route::get('/user', function (Request $request): array {
    /** @var User $user */
    $user = $request->user();

    return $user->only(['id', 'name', 'email']);
})->middleware(['auth:sanctum', 'throttle:60,1'])->name('api.user');
