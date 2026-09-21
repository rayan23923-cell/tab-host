<?php

namespace App\Http\Controllers;

use App\Models\ActivityLog;
use App\Models\Setting;
use Illuminate\Http\Request;

class SettingController extends Controller
{
    public function edit()
    {
        return view('settings.edit');
    }

    public function update(Request $request)
    {
        $data = $request->validate([
            'clinic_name' => 'required|string|max:120',
            'clinic_phone' => 'nullable|string|max:60',
            'clinic_address' => 'nullable|string|max:255',
            'prescription_footer' => 'nullable|string|max:255',
            'default_appointment_minutes' => 'required|integer|between:5,240',
            'usd_rate' => 'required|numeric|gt:0|max:100000',
        ]);
        foreach ($data as $name => $value) {
            Setting::put($name, (string) $value);
        }
        ActivityLog::record('settings.update', null, 'تحديث إعدادات العيادة');

        return back()->with('success', 'تم حفظ الإعدادات.');
    }
}
