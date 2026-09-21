<?php

use App\Http\Middleware\EnsureUserIsActive;
use App\Http\Middleware\ForcePasswordChange;
use App\Http\Middleware\SecurityHeaders;
use Illuminate\Foundation\Application;
use Illuminate\Foundation\Configuration\Exceptions;
use Illuminate\Foundation\Configuration\Middleware;

return Application::configure(basePath: dirname(__DIR__))
    ->withRouting(
        web: __DIR__.'/../routes/web.php',
        commands: __DIR__.'/../routes/console.php',
        health: '/up',
    )
    ->withMiddleware(function (Middleware $middleware): void {
        // The app sits behind nginx and the Caddy HTTPS front end: trust their X-Forwarded-* headers so that
        // the client address (login throttling, activity log) and the https scheme are the real ones.
        $middleware->trustProxies(at: '*');
        $middleware->append(SecurityHeaders::class);
        // Lets logoutOtherDevices() end the other sessions of an account when its password changes.
        $middleware->web(append: [\Illuminate\Session\Middleware\AuthenticateSession::class]);
        $middleware->alias([
            'active' => EnsureUserIsActive::class,
            'password.fresh' => ForcePasswordChange::class,
        ]);
        $middleware->redirectGuestsTo(fn () => route('login'));
    })
    ->withExceptions(function (Exceptions $exceptions): void {
        //
    })->create();
