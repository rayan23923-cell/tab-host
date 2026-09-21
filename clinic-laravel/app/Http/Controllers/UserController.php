<?php

namespace App\Http\Controllers;

use App\Models\ActivityLog;
use App\Models\User;
use App\Support\ClinicContext;
use App\Support\Permissions;
use Illuminate\Http\Request;
use Illuminate\Support\Str;
use Illuminate\Validation\Rule;
use Illuminate\Validation\Rules\Password;

/** The clinic administrator's staff list. Everything here is limited to the administrator's own clinic. */
class UserController extends Controller
{
    public function index()
    {
        return view('users.index', ['users' => User::ofCurrentClinic()->orderByDesc('is_active')->orderBy('name')->get()]);
    }

    public function create()
    {
        return view('users.form', ['user' => new User(['role' => 'reception', 'is_active' => true])]);
    }

    public function store(Request $request)
    {
        $data = $this->validated($request, null) + $request->validate(['password' => ['required', 'confirmed', Password::min(10)->letters()->numbers()]]);
        $user = User::create($data + ['must_change_password' => true, 'clinic_id' => ClinicContext::require()]);
        ActivityLog::record('user.create', $user, 'إنشاء مستخدم '.$user->name.' ('.$user->roleLabel().')');

        return redirect()->route('users.index')->with('success', 'تم إنشاء المستخدم. سيُطلب منه تغيير كلمة المرور عند أول دخول.');
    }

    public function edit(User $user)
    {
        return view('users.form', ['user' => $user]);
    }

    public function update(Request $request, User $user)
    {
        $data = $this->validated($request, $user);
        $isSelf = $request->user()->is($user);

        // An administrator cannot lock themselves out, and the clinic's last administrator cannot be demoted or disabled.
        if ($isSelf && (! $data['is_active'] || $data['role'] !== 'admin')) {
            return back()->withInput()->with('error', 'لا يمكنك تعطيل حسابك أو تغيير دورك بنفسك.');
        }
        if ($user->role === 'admin' && ($data['role'] !== 'admin' || ! $data['is_active'])
            && User::ofCurrentClinic()->where('role', 'admin')->where('is_active', true)->whereKeyNot($user->id)->doesntExist()) {
            return back()->withInput()->with('error', 'يجب أن يبقى مدير فعّال واحد على الأقل في العيادة.');
        }

        $user->update($data);
        ActivityLog::record('user.update', $user, 'تعديل المستخدم '.$user->name);

        return redirect()->route('users.index')->with('success', 'تم حفظ المستخدم.');
    }

    public function resetPassword(Request $request, User $user)
    {
        $temporary = Str::password(14, symbols: false);
        $user->update(['password' => $temporary, 'must_change_password' => true]);
        ActivityLog::record('user.reset-password', $user, 'إعادة تعيين كلمة مرور '.$user->name);

        // Shown once, on the next page only; it is never stored in readable form.
        return redirect()->route('users.index')->with('temporary_password', ['name' => $user->name, 'password' => $temporary]);
    }

    private function validated(Request $request, ?User $user): array
    {
        $data = $request->validate([
            'name' => 'required|string|max:120',
            'email' => ['required', 'email', 'max:190', Rule::unique('users', 'email')->ignore($user?->id)],
            'role' => ['required', Rule::in(array_keys(Permissions::ROLES))],
            'phone' => 'nullable|string|max:30',
            'specialty' => 'nullable|string|max:120',
            'extra_permissions' => 'nullable|array',
            'extra_permissions.*' => ['string', Rule::in(array_keys(Permissions::CLINIC))],
        ]);
        $data['is_active'] = $request->boolean('is_active');
        // Extras only make sense for what the role does not already include.
        $data['extra_permissions'] = array_values(array_diff($data['extra_permissions'] ?? [], Permissions::forRole($data['role']))) ?: null;

        return $data;
    }
}
