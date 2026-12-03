<?php

namespace App\Http\Controllers;

use Illuminate\Http\JsonResponse;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Redis;
use Throwable;

final class LabReadinessController
{
    public function __invoke(): JsonResponse
    {
        try {
            DB::selectOne('SELECT 1');
            Redis::connection()->ping();
        } catch (Throwable) {
            return response()->json(['ready' => false], 503)->header('Cache-Control', 'no-store');
        }

        return response()->json(['ready' => true])->header('Cache-Control', 'no-store');
    }
}
