<?php

namespace App\Http\Controllers;

use App\Models\ActivityLog;
use App\Models\FollowUp;
use App\Models\Patient;
use Illuminate\Http\Request;

class FollowUpController extends Controller
{
    public function store(Request $request, Patient $patient)
    {
        $data = $request->validate([
            'title' => 'required|string|max:160',
            'description' => 'nullable|string|max:2000',
            'scheduled_on' => 'required|date',
        ]);
        $followUp = $patient->followUps()->create($data + ['created_by' => $request->user()->id]);
        ActivityLog::record('followup.create', $followUp, 'متابعة "'.$followUp->title.'" للمريض '.$patient->name);

        return redirect()->to(route('patients.show', $patient).'#followups')->with('success', 'تمت إضافة المتابعة.');
    }

    public function toggle(FollowUp $followUp)
    {
        $followUp->update(['is_completed' => ! $followUp->is_completed]);

        return back();
    }

    public function destroy(FollowUp $followUp)
    {
        $patient = $followUp->patient;
        $followUp->delete();

        return redirect()->to(route('patients.show', $patient).'#followups')->with('success', 'تم حذف المتابعة.');
    }
}
