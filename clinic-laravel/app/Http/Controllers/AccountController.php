<?php

namespace App\Http\Controllers;

use App\Models\ActivityLog;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Hash;
use Illuminate\Validation\Rules\Password;

class AccountController extends Controller
{
    public function password()
    {
        return view('account.password');
    }

    public function updatePassword(Request $request)
    {
        $request->validate([
            'current_password' => ['required', 'current_password'],
            'password' => ['required', 'confirmed', 'different:current_password', Password::min(10)->letters()->numbers()],
        ]);

        $request->user()->update(['password' => $request->input('password'), 'must_change_password' => false]);
        ActivityLog::record('password.change', $request->user(), 'تغيير كلمة المرور');
        // Other sessions of this account are signed out, so a stolen session dies with the old password.
        \Illuminate\Support\Facades\Auth::logoutOtherDevices($request->input('password'));

        return redirect()->route('dashboard')->with('success', 'تم تغيير كلمة المرور.');
    }
}
