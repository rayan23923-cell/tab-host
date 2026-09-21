<?php

namespace App\Http\Controllers\Auth;

use App\Http\Controllers\Controller;
use App\Models\ActivityLog;
use App\Models\User;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\Str;
use Illuminate\Validation\ValidationException;

class LoginController extends Controller
{
    private const MAX_FAILURES_PER_ACCOUNT = 5;
    private const MAX_FAILURES_PER_IP = 20;
    private const LOCK_SECONDS = 900;

    public function show()
    {
        return view('auth.login');
    }

    public function store(Request $request)
    {
        $data = $request->validate(['email' => 'required|email', 'password' => 'required|string']);

        $accountKey = 'login|'.Str::lower($data['email']).'|'.$request->ip();
        $ipKey = 'login-ip|'.$request->ip();
        foreach ([[$accountKey, self::MAX_FAILURES_PER_ACCOUNT], [$ipKey, self::MAX_FAILURES_PER_IP]] as [$key, $max]) {
            if (RateLimiter::tooManyAttempts($key, $max)) {
                $minutes = (int) ceil(RateLimiter::availableIn($key) / 60);
                throw ValidationException::withMessages(['email' => "محاولات دخول كثيرة. حاول مرة أخرى بعد {$minutes} دقيقة."]);
            }
        }

        $user = User::where('email', $data['email'])->first();
        // Checking against a throw-away hash when the account does not exist keeps the response time the same either way.
        $valid = Hash::check($data['password'], $user?->password ?? Hash::make(Str::random(24)));
        if (! $user || ! $valid || ! $user->is_active) {
            RateLimiter::hit($accountKey, self::LOCK_SECONDS);
            RateLimiter::hit($ipKey, self::LOCK_SECONDS);
            ActivityLog::record('login.failed', null, 'محاولة دخول فاشلة: '.$data['email']);
            throw ValidationException::withMessages(['email' => 'بيانات الدخول غير صحيحة.']);
        }

        if ($user->clinic_id && ! $user->clinic->is_active) {
            ActivityLog::record('login.blocked', $user, 'محاولة دخول إلى عيادة معطّلة: '.$user->email, $user->clinic_id);
            throw ValidationException::withMessages(['email' => 'هذه العيادة معطّلة حالياً. تواصل مع إدارة النظام.']);
        }

        RateLimiter::clear($accountKey);
        Auth::login($user, $request->boolean('remember'));
        $request->session()->regenerate();
        $user->forceFill(['last_login_at' => now()])->save();
        ActivityLog::record('login', $user, 'تسجيل دخول');

        return redirect()->intended(route('dashboard'));
    }

    public function destroy(Request $request)
    {
        ActivityLog::record('logout', $request->user(), 'تسجيل خروج');
        Auth::logout();
        $request->session()->invalidate();
        $request->session()->regenerateToken();

        return redirect()->route('login');
    }
}
