<?php

namespace App\Http\Controllers;

use App\Models\ActivityLog;
use App\Models\Patient;
use App\Models\TreatmentPlan;
use App\Models\TreatmentPlanItem;
use App\Models\User;
use App\Support\ClinicContext;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;

class TreatmentPlanController extends Controller
{
    public function store(Request $request, Patient $patient)
    {
        $data = $request->validate([
            'title' => 'required|string|max:160',
            'doctor_id' => ['nullable', ClinicContext::exists('users')],
            'planned_on' => 'required|date',
            'notes' => 'nullable|string|max:3000',
            'items' => 'required|array|min:1',
            'items.*.name' => 'required|string|max:160',
            'items.*.tooth_id' => 'nullable|string|max:10',
            'items.*.service_id' => ['nullable', ClinicContext::exists('services')],
            'items.*.cost' => 'required|numeric|min:0|max:1000000000',
            'items.*.expense' => 'nullable|numeric|min:0|max:1000000000',
            'items.*.doctor_percentage' => 'nullable|numeric|between:0,100',
        ]);

        $plan = DB::transaction(function () use ($data, $patient) {
            $plan = $patient->plans()->create([
                'title' => $data['title'],
                'doctor_id' => $data['doctor_id'] ?? null,
                'planned_on' => $data['planned_on'],
                'notes' => $data['notes'] ?? null,
                'tooth_ids' => collect($data['items'])->pluck('tooth_id')->filter()->unique()->values()->all(),
            ]);
            foreach ($data['items'] as $item) {
                $plan->items()->create([
                    'name' => $item['name'],
                    'tooth_id' => $item['tooth_id'] ?? null,
                    'service_id' => $item['service_id'] ?? null,
                    'cost' => $item['cost'],
                    'expense' => $item['expense'] ?? 0,
                    'doctor_percentage' => $item['doctor_percentage'] ?? 0,
                ]);
            }

            return $plan;
        });
        ActivityLog::record('plan.create', $plan, 'خطة علاج "'.$plan->title.'" للمريض '.$patient->name);

        return redirect()->route('plans.show', $plan)->with('success', 'تم إنشاء خطة العلاج.');
    }

    public function show(TreatmentPlan $plan)
    {
        $plan->load(['patient', 'doctor', 'items', 'payments.receiver']);

        return view('plans.show', ['plan' => $plan, 'doctors' => User::doctors()->get()]);
    }

    public function update(Request $request, TreatmentPlan $plan)
    {
        $data = $request->validate([
            'status' => ['required', Rule::in(array_keys(TreatmentPlan::STATUSES))],
            'notes' => 'nullable|string|max:3000',
        ]);
        $plan->update($data);
        ActivityLog::record('plan.update', $plan, 'تحديث خطة العلاج "'.$plan->title.'"');

        return back()->with('success', 'تم تحديث الخطة.');
    }

    public function toggleItem(TreatmentPlanItem $item)
    {
        $item->update(['is_done' => ! $item->is_done, 'done_on' => $item->is_done ? null : today()]);

        // The plan follows its items: nothing done = planned, all done = completed, otherwise in progress.
        $plan = $item->plan;
        if ($plan->status !== 'cancelled') {
            $total = $plan->items()->count();
            $done = $plan->items()->where('is_done', true)->count();
            $plan->update(['status' => $done === 0 ? 'planned' : ($done === $total ? 'completed' : 'in_progress')]);
        }

        return back();
    }

    public function destroy(TreatmentPlan $plan)
    {
        if ($plan->payments()->exists()) {
            return back()->with('error', 'لا يمكن حذف خطة عليها دفعات. ألغِ الخطة بدلاً من حذفها.');
        }
        $patient = $plan->patient;
        ActivityLog::record('plan.delete', $plan, 'حذف خطة العلاج "'.$plan->title.'"');
        $plan->delete();

        return redirect()->route('patients.show', $patient)->with('success', 'تم حذف الخطة.');
    }
}
