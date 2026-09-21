<?php

namespace App\Http\Controllers;

use App\Models\ActivityLog;
use App\Models\Appointment;
use App\Models\Patient;
use App\Models\Setting;
use App\Models\User;
use App\Support\ClinicContext;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Validation\Rule;
use Illuminate\Validation\ValidationException;

class AppointmentController extends Controller
{
    public function index(Request $request)
    {
        $date = Carbon::parse($request->query('date', today()->toDateString()))->startOfDay();
        $doctorId = $request->query('doctor_id');
        $status = $request->query('status');

        $appointments = Appointment::with(['patient', 'doctor'])
            ->whereDate('starts_at', $date)
            ->when($doctorId, fn ($q) => $q->where('doctor_id', $doctorId))
            ->when($status, fn ($q) => $q->where('status', $status))
            ->orderBy('starts_at')
            ->get();

        return view('appointments.index', [
            'appointments' => $appointments,
            'date' => $date,
            'doctors' => User::doctors()->get(),
            'doctorId' => $doctorId,
            'status' => $status,
        ]);
    }

    public function create(Request $request)
    {
        $start = Carbon::parse($request->query('date', today()->toDateString()))->setTime(9, 0);

        return view('appointments.form', [
            'appointment' => new Appointment([
                'patient_id' => $request->query('patient_id'),
                'starts_at' => $start,
                'ends_at' => $start->copy()->addMinutes($this->defaultMinutes()),
                'status' => 'scheduled',
            ]),
            'patients' => Patient::where('is_archived', false)->orderBy('name')->limit(1000)->get(['id', 'name', 'file_no']),
            'doctors' => User::doctors()->get(),
            'minutes' => $this->defaultMinutes(),
        ]);
    }

    public function store(Request $request)
    {
        $appointment = Appointment::create($this->validated($request) + ['created_by' => $request->user()->id]);
        ActivityLog::record('appointment.create', $appointment, 'موعد جديد للمريض '.$appointment->patient->name);

        return redirect()->route('appointments.index', ['date' => $appointment->starts_at->toDateString()])->with('success', 'تم حجز الموعد.');
    }

    public function edit(Appointment $appointment)
    {
        return view('appointments.form', [
            'appointment' => $appointment,
            'patients' => Patient::where('is_archived', false)->orWhere('id', $appointment->patient_id)->orderBy('name')->limit(1000)->get(['id', 'name', 'file_no']),
            'doctors' => User::doctors()->get(),
            'minutes' => (int) $appointment->starts_at->diffInMinutes($appointment->ends_at),
        ]);
    }

    public function update(Request $request, Appointment $appointment)
    {
        $appointment->update($this->validated($request, $appointment));
        ActivityLog::record('appointment.update', $appointment, 'تعديل موعد المريض '.$appointment->patient->name);

        return redirect()->route('appointments.index', ['date' => $appointment->starts_at->toDateString()])->with('success', 'تم تعديل الموعد.');
    }

    public function status(Request $request, Appointment $appointment)
    {
        $data = $request->validate(['status' => ['required', Rule::in(array_keys(Appointment::STATUSES))]]);
        $appointment->update($data);
        ActivityLog::record('appointment.status', $appointment, 'حالة الموعد: '.$appointment->statusLabel());

        return back()->with('success', 'تم تحديث حالة الموعد.');
    }

    public function destroy(Appointment $appointment)
    {
        $date = $appointment->starts_at->toDateString();
        ActivityLog::record('appointment.delete', $appointment, 'حذف موعد المريض '.$appointment->patient->name);
        $appointment->delete();

        return redirect()->route('appointments.index', ['date' => $date])->with('success', 'تم حذف الموعد.');
    }

    private function validated(Request $request, ?Appointment $current = null): array
    {
        $data = $request->validate([
            'patient_id' => ['required', ClinicContext::exists('patients')],
            'doctor_id' => ['nullable', ClinicContext::exists('users')->whereIn('role', ['doctor', 'dentist'])->where('is_active', true)],
            'starts_at' => 'required|date',
            'duration' => 'required|integer|between:5,480',
            'status' => ['required', Rule::in(array_keys(Appointment::STATUSES))],
            'room' => 'nullable|string|max:40',
            'reason' => 'nullable|string|max:255',
            'notes' => 'nullable|string|max:2000',
        ]);

        $start = Carbon::parse($data['starts_at']);
        $end = $start->copy()->addMinutes((int) $data['duration']);

        if (! empty($data['doctor_id']) && ! in_array($data['status'], Appointment::FREE_STATUSES, true)) {
            $clash = Appointment::conflicts((int) $data['doctor_id'], $start, $end, $current?->id)->with('patient')->first();
            if ($clash) {
                throw ValidationException::withMessages([
                    'starts_at' => 'الطبيب لديه موعد آخر في هذا الوقت ('.$clash->starts_at->format('H:i').' - '.$clash->ends_at->format('H:i').' للمريض '.$clash->patient->name.').',
                ]);
            }
        }

        unset($data['duration']);

        return $data + ['starts_at' => $start, 'ends_at' => $end];
    }

    private function defaultMinutes(): int
    {
        return max(5, (int) Setting::get('default_appointment_minutes', '30'));
    }
}
