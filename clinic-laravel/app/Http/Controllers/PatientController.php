<?php

namespace App\Http\Controllers;

use App\Models\ActivityLog;
use App\Models\Drug;
use App\Models\MedicalCondition;
use App\Models\Patient;
use App\Models\Service;
use App\Models\User;
use App\Support\ClinicContext;
use App\Support\Permissions;
use Illuminate\Http\Request;

class PatientController extends Controller
{
    public function index(Request $request)
    {
        $archived = $request->boolean('archived');
        $patients = Patient::query()
            ->where('is_archived', $archived)
            ->search($request->query('q'))
            ->orderBy('name')
            ->paginate(20)
            ->withQueryString();

        return view('patients.index', ['patients' => $patients, 'q' => $request->query('q'), 'archived' => $archived]);
    }

    public function create()
    {
        return view('patients.form', ['patient' => new Patient(['sex' => 'male', 'marital_status' => 'single']), 'doctors' => User::doctors()->get()]);
    }

    public function store(Request $request)
    {
        $patient = Patient::create($this->validated($request) + ['created_by' => $request->user()->id]);
        ActivityLog::record('patient.create', $patient, 'تسجيل المريض '.$patient->name);

        return redirect()->route('patients.show', $patient)->with('success', 'تم تسجيل المريض برقم ملف '.$patient->file_no);
    }

    public function show(Patient $patient)
    {
        $patient->load([
            'assignedDoctor', 'conditions',
            'appointments' => fn ($q) => $q->with('doctor')->latest('starts_at')->limit(15),
            'plans' => fn ($q) => $q->with(['items', 'payments', 'doctor'])->latest('planned_on'),
            'payments' => fn ($q) => $q->with('receiver')->latest('paid_on')->latest('id'),
            'prescriptions' => fn ($q) => $q->with(['items', 'doctor'])->latest('prescribed_on'),
            'followUps' => fn ($q) => $q->orderBy('is_completed')->orderBy('scheduled_on'),
            'files' => fn ($q) => $q->latest(),
        ]);

        return view('patients.show', [
            'patient' => $patient,
            'allConditions' => MedicalCondition::where('is_active', true)->orderBy('type')->orderBy('name')->get(),
            'doctors' => User::doctors()->get(),
            'services' => Service::where('is_active', true)->orderBy('name')->get(),
            'drugs' => Drug::where('is_active', true)->orderBy('name')->get(['id', 'name']),
            'canSeeMoney' => Permissions::has(auth()->user(), 'plans.view'),
        ]);
    }

    public function edit(Patient $patient)
    {
        return view('patients.form', ['patient' => $patient, 'doctors' => User::doctors()->get()]);
    }

    public function update(Request $request, Patient $patient)
    {
        $patient->update($this->validated($request));
        ActivityLog::record('patient.update', $patient, 'تعديل بيانات المريض '.$patient->name);

        return redirect()->route('patients.show', $patient)->with('success', 'تم حفظ التعديلات.');
    }

    public function archive(Patient $patient)
    {
        $patient->update(['is_archived' => true]);
        ActivityLog::record('patient.archive', $patient, 'أرشفة المريض '.$patient->name);

        return redirect()->route('patients.index')->with('success', 'تمت أرشفة المريض. يمكن استرجاعه من قائمة المؤرشفين.');
    }

    public function restore(Patient $patient)
    {
        $patient->update(['is_archived' => false]);
        ActivityLog::record('patient.restore', $patient, 'استرجاع المريض '.$patient->name);

        return redirect()->route('patients.show', $patient)->with('success', 'تم استرجاع المريض.');
    }

    private function validated(Request $request): array
    {
        $data = $request->validate([
            'name' => 'required|string|max:160',
            'sex' => 'required|in:male,female',
            'age' => 'nullable|integer|between:0,130',
            'birth_date' => 'nullable|date|before_or_equal:today',
            'phone' => ['nullable', 'string', 'max:30', 'regex:/^[0-9+\-\s()]{6,30}$/'],
            'email' => 'nullable|email|max:190',
            'address' => 'nullable|string|max:255',
            'occupation' => 'nullable|string|max:120',
            'marital_status' => 'required|in:single,married,divorced,widowed',
            'referral_doctor' => 'nullable|string|max:120',
            'assigned_doctor_id' => ['nullable', ClinicContext::exists('users')],
            'medical_history' => 'nullable|string|max:5000',
            'allergies' => 'nullable|string|max:2000',
            'drug_sensitivity' => 'nullable|string|max:2000',
            'current_medications' => 'nullable|string|max:2000',
        ]);
        $data['is_pregnant'] = $data['sex'] === 'female' && $request->boolean('is_pregnant');

        return $data;
    }
}
