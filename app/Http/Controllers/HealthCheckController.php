<?php

namespace App\Http\Controllers;

use Illuminate\Http\JsonResponse;

class HealthCheckController extends Controller
{
    public function __invoke(): JsonResponse
    {
        $response = response()->json(['status' => 'ok']);

        if ($releaseId = config('app.release_id')) {
            $response->header('X-Backend-Release', $releaseId);
        }

        return $response;
    }
}
