<?php

namespace App\Http\Controllers;

use App\Models\ActivityLog;
use App\Models\Clinic;
use App\Models\User;
use App\Support\ClinicDefaults;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Illuminate\Validation\Rules\Password;

/**
 * The super admin's screens: create clinics, switch them on and off, reset a clinic administrator's password.
 * None of them reads a clinic's patients or files.
 */
class ClinicController extends Controller
{
    public function index()
    {
        $clinics = Clinic::orderByDesc('is_active')->orderBy('name')->get();

        return view('clinics.index', [
            'clinics' => $clinics,
            'stats' => $clinics->mapWithKeys(fn (Clinic $c) => [$c->id => $c->stats()]),
        ]);
    }

    public function create()
    {
        return view('clinics.form', ['clinic' => new Clinic(['is_active' => true])]);
    }

    public function store(Request $request)
    {
        $data = $request->validate([
            'name' => 'required|string|max:160',
            'phone' => 'nullable|string|max:60',
            'address' => 'nullable|string|max:255',
            'notes' => 'nullable|string|max:2000',
            'admin_name' => 'required|string|max:120',
            'admin_email' => 'required|email|max:190|unique:users,email',
            'admin_password' => ['required', 'confirmed', Password::min(10)->letters()->numbers()],
        ]);

        $clinic = DB::transaction(function () use ($data) {
            $clinic = Clinic::create(['name' => $data['name'], 'phone' => $data['phone'] ?? null, 'address' => $data['address'] ?? null, 'notes' => $data['notes'] ?? null]);
            User::create([
                'name' => $data['admin_name'], 'email' => $data['admin_email'], 'password' => $data['admin_password'],
                'role' => 'admin', 'clinic_id' => $clinic->id, 'is_active' => true, 'must_change_password' => true,
            ]);
            ClinicDefaults::seed($clinic);

            return $clinic;
        });
        ActivityLog::record('clinic.create', $clinic, 'إنشاء العيادة «'.$clinic->name.'»', $clinic->id);

        return redirect()->route('clinics.show', $clinic)->with('success', 'تم إنشاء العيادة ومديرها. سيُطلب من المدير تغيير كلمة المرور عند أول دخول.');
    }

    public function show(Clinic $clinic)
    {
        return view('clinics.show', [
            'clinic' => $clinic,
            'stats' => $clinic->stats(),
            'users' => User::where('clinic_id', $clinic->id)->orderBy('role')->orderBy('name')->get(),
        ]);
    }

    public function edit(Clinic $clinic)
    {
        return view('clinics.form', ['clinic' => $clinic]);
    }

    public function update(Request $request, Clinic $clinic)
    {
        $data = $request->validate([
            'name' => 'required|string|max:160',
            'phone' => 'nullable|string|max:60',
            'address' => 'nullable|string|max:255',
            'notes' => 'nullable|string|max:2000',
        ]);
        $clinic->update($data);
        ActivityLog::record('clinic.update', $clinic, 'تعديل بيانات العيادة «'.$clinic->name.'»', $clinic->id);

        return redirect()->route('clinics.show', $clinic)->with('success', 'تم حفظ بيانات العيادة.');
    }

    /** Switches a clinic on or off. Off: its staff cannot log in and are signed out on their next click; nothing is deleted. */
    public function toggle(Request $request, Clinic $clinic)
    {
        if ($clinic->is_active) {
            $clinic->deactivate($request->validate(['reason' => 'nullable|string|max:255'])['reason'] ?? null);
            ActivityLog::record('clinic.deactivate', $clinic, 'تعطيل العيادة «'.$clinic->name.'»', $clinic->id);
            $message = 'تم تعطيل العيادة. لا يستطيع موظفوها الدخول وبياناتها محفوظة.';
        } else {
            $clinic->activate();
            ActivityLog::record('clinic.activate', $clinic, 'تفعيل العيادة «'.$clinic->name.'»', $clinic->id);
            $message = 'تم تفعيل العيادة.';
        }

        return back()->with('success', $message);
    }

    public function resetAdminPassword(Clinic $clinic, int $user)
    {
        $admin = User::where('clinic_id', $clinic->id)->where('role', 'admin')->findOrFail($user);
        $temporary = Str::password(14, symbols: false);
        $admin->update(['password' => $temporary, 'must_change_password' => true]);
        ActivityLog::record('clinic.admin-reset', $admin, 'إعادة تعيين كلمة مرور مدير العيادة '.$admin->name, $clinic->id);

        return redirect()->route('clinics.show', $clinic)->with('temporary_password', ['name' => $admin->name, 'password' => $temporary]);
    }
}
