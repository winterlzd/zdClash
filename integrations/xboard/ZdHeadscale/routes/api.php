<?php

use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\Route;
use Plugin\ZdHeadscale\Control;
use Plugin\ZdHeadscale\Devices;
use Plugin\ZdHeadscale\Plugin;
use Plugin\ZdHeadscale\Relays;

Route::prefix('/api/v1/zd-headscale')->group(function () {
    Route::get('console', function () {
        $nonce = base64_encode(random_bytes(18));
        $page = str_replace(
            ['<script>', '<style>'], ['<script nonce="'.$nonce.'">', '<style nonce="'.$nonce.'">'],
            file_get_contents(__DIR__.'/../console.html'),
        );
        return response($page)
            ->header('Content-Type', 'text/html; charset=UTF-8')
            ->header('Cache-Control', 'private, no-store')
            ->header('X-Content-Type-Options', 'nosniff')
            ->header('Referrer-Policy', 'no-referrer')
            ->header('Content-Security-Policy', "default-src 'none'; style-src 'nonce-{$nonce}'; script-src 'nonce-{$nonce}'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'");
    });
    Route::middleware(['admin', 'throttle:60,1'])->group(function () {
        Route::get('admin', function () {
            return response()->json(Devices::summary())->header('Cache-Control', 'no-store');
        });
        Route::post('admin/sync', function () {
            Plugin::sync();
            return response()->json(Devices::summary())->header('Cache-Control', 'no-store');
        });
        Route::post('admin/{id}', function (Request $request, int $id) {
            return response()->json(Devices::handle($request, $id, true))->header('Cache-Control', 'no-store');
        })->whereNumber('id');
    });
    Route::post('relay', function (Request $request) {
        abort_unless(hash_equals(Control::secret('gateway'), (string)$request->header('X-Zd-Gateway')), 403);
        return response()->json(Relays::handle($request))->header('Cache-Control', 'no-store');
    });
});

Route::post('/api/v1/user/zd-headscale/device', function (Request $request) {
    abort_unless(hash_equals(Control::secret('gateway'), (string)$request->header('X-Zd-Gateway')), 403);
    $id = (int)Auth::guard('sanctum')->id();
    abort_unless($id > 0, 401);
    return response()->json(Devices::handle($request, $id))->header('Cache-Control', 'no-store');
})->middleware(['user', 'throttle:45,1']);
