<?php

namespace App\Http\Controllers;

use App\Models\ActivityLog;
use App\Models\Drug;
use App\Models\Patient;
use App\Models\Prescription;
use App\Models\User;
use App\Support\ClinicContext;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

class PrescriptionController extends Controller
{
    public function create(Patient $patient)
    {
        return view('prescriptions.create', [
            'patient' => $patient,
            'drugs' => Drug::where('is_active', true)->orderBy('name')->get(),
            'doctors' => User::doctors()->get(),
        ]);
    }

    public function store(Request $request, Patient $patient)
    {
        $data = $request->validate([
            'doctor_id' => ['nullable', ClinicContext::exists('users')],
            'prescribed_on' => 'required|date',
            'notes' => 'nullable|string|max:2000',
            'items' => 'required|array|min:1|max:30',
            'items.*.drug_name' => 'required|string|max:190',
            'items.*.dose' => 'nullable|string|max:120',
            'items.*.frequency' => 'nullable|string|max:120',
            'items.*.duration' => 'nullable|string|max:120',
            'items.*.instructions' => 'nullable|string|max:255',
        ]);

        $prescription = DB::transaction(function () use ($data, $patient, $request) {
            $rx = $patient->prescriptions()->create([
                'doctor_id' => $data['doctor_id'] ?? ($request->user()->isDoctor() ? $request->user()->id : null),
                'prescribed_on' => $data['prescribed_on'],
                'notes' => $data['notes'] ?? null,
            ]);
            foreach (array_values($data['items']) as $i => $item) {
                $drug = Drug::where('name', $item['drug_name'])->first();
                $rx->items()->create($item + ['drug_id' => $drug?->id, 'sort_order' => $i]);
            }

            return $rx;
        });
        ActivityLog::record('prescription.create', $prescription, 'وصفة طبية للمريض '.$patient->name);

        $flash = ['success' => 'تم حفظ الوصفة.'];
        if ($patient->is_pregnant) {
            $risky = Drug::where('pregnancy_warning', true)->whereIn('name', $prescription->items->pluck('drug_name'))->pluck('name');
            if ($risky->isNotEmpty()) {
                $flash['warning'] = 'تنبيه: المريضة حامل، وهذه الأدوية عليها تحذير للحمل: '.$risky->join('، ');
            }
        }

        return redirect()->route('prescriptions.show', $prescription)->with($flash);
    }

    public function show(Prescription $prescription)
    {
        $prescription->load(['patient', 'doctor', 'items']);

        return view('prescriptions.show', ['prescription' => $prescription]);
    }

    public function destroy(Prescription $prescription)
    {
        $patient = $prescription->patient;
        ActivityLog::record('prescription.delete', $prescription, 'حذف وصفة المريض '.$patient->name);
        $prescription->delete();

        return redirect()->to(route('patients.show', $patient).'#prescriptions')->with('success', 'تم حذف الوصفة.');
    }
}
