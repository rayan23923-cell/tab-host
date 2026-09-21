<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

/** New accounts and reset passwords must be replaced by the user before anything else can be opened. */
class ForcePasswordChange
{
    public function handle(Request $request, Closure $next): Response
    {
        if ($request->user()?->must_change_password) {
            return redirect()->route('account.password')->with('warning', 'يجب تغيير كلمة المرور قبل المتابعة.');
        }

        return $next($request);
    }
}
