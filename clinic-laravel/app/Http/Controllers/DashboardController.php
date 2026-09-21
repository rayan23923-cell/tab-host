<?php

namespace App\Http\Controllers;

use App\Models\Appointment;
use App\Models\FollowUp;
use App\Models\Patient;
use App\Models\Payment;
use App\Models\QueueEntry;
use App\Support\Permissions;
use Illuminate\Http\Request;

class DashboardController extends Controller
{
    public function __invoke(Request $request)
    {
        $user = $request->user();
        if ($user->isSuperAdmin()) {
            return redirect()->route('clinics.index');
        }
        $today = today();

        $appointmentsQuery = Appointment::with(['patient', 'doctor'])
            ->whereDate('starts_at', $today)
            ->orderBy('starts_at');
        if ($user->isDoctor()) {
            $appointmentsQuery->where('doctor_id', $user->id);
        }
        $appointments = $appointmentsQuery->get();

        $stats = [
            'patients' => Patient::where('is_archived', false)->count(),
            'appointments_today' => $appointments->count(),
            'waiting' => QueueEntry::whereDate('queue_date', $today)->where('status', 'waiting')->count(),
            'new_patients_month' => Patient::whereYear('created_at', $today->year)->whereMonth('created_at', $today->month)->count(),
        ];
        if (Permissions::has($user, 'reports.view') || Permissions::has($user, 'payments.manage')) {
            $stats['income_month'] = (float) Payment::whereYear('paid_on', $today->year)->whereMonth('paid_on', $today->month)->sum('amount');
        }

        return view('dashboard', [
            'stats' => $stats,
            'appointments' => $appointments,
            'followUps' => FollowUp::with('patient')->where('is_completed', false)
                ->whereDate('scheduled_on', '<=', $today->copy()->addDays(3))->orderBy('scheduled_on')->limit(8)->get(),
            'recentPatients' => Patient::where('is_archived', false)->latest()->limit(6)->get(),
        ]);
    }
}
