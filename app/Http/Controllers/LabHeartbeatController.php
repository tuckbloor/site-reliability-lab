<?php

namespace App\Http\Controllers;

use App\Support\LabPresence;
use Illuminate\Http\Request;
use Illuminate\Http\Response;

final class LabHeartbeatController extends Controller
{
    public function __invoke(Request $request, LabPresence $presence): Response
    {
        $presence->touch($request);

        return response()->noContent()->header('Cache-Control', 'no-store');
    }
}
