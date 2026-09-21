<?php

namespace App\Providers;

use App\Support\Permissions;
use Illuminate\Support\Facades\Gate;
use Illuminate\Support\Facades\URL;
use Illuminate\Support\ServiceProvider;
use Illuminate\Pagination\Paginator;

class AppServiceProvider extends ServiceProvider
{
    public function register(): void
    {
        //
    }

    public function boot(): void
    {
        // Served under a path prefix (https://host/clinic) behind a proxy that strips it: generate every link
        // and redirect with the public root URL so they keep the prefix and the https scheme.
        $url = (string) config('app.url');
        if ($url !== '' && ! $this->app->runningUnitTests()) {
            URL::forceRootUrl($url);
            if (str_starts_with($url, 'https://')) {
                URL::forceScheme('https');
            }
        }

        Paginator::defaultView('pagination.clinic');

        // One gate per permission key, so routes can say ->middleware('can:patients.view').
        foreach (array_keys(Permissions::ALL) as $permission) {
            Gate::define($permission, fn ($user) => Permissions::has($user, $permission));
        }
    }
}
