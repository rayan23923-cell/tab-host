<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Symfony\Component\HttpFoundation\Response;

/** A user who is deactivated while logged in loses access on the very next request. */
class EnsureUserIsActive
{
    public function handle(Request $request, Closure $next): Response
    {
        $user = $request->user();
        if ($user && (! $user->is_active || ($user->clinic_id && ! $user->clinic?->is_active))) {
            Auth::logout();
            $request->session()->invalidate();
            $request->session()->regenerateToken();

            return redirect()->route('login')->withErrors(['email' => $user->is_active ? 'هذه العيادة معطّلة حالياً. تواصل مع إدارة النظام.' : 'تم تعطيل هذا الحساب. راجع مدير النظام.']);
        }

        return $next($request);
    }
}
