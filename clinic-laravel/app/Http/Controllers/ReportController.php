<?php

namespace App\Http\Controllers;

use App\Models\Appointment;
use App\Models\Expense;
use App\Models\Patient;
use App\Models\Payment;
use App\Models\TreatmentPlanItem;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;

/** Monthly figures: money in, money out, doctors' shares, appointments. */
class ReportController extends Controller
{
    public function index(Request $request)
    {
        $month = Carbon::parse(($request->query('month') ?: today()->format('Y-m')).'-01');
        $payments = Payment::whereYear('paid_on', $month->year)->whereMonth('paid_on', $month->month);
        $expenses = Expense::whereYear('spent_on', $month->year)->whereMonth('spent_on', $month->month);

        $income = (float) (clone $payments)->sum('amount');
        $spent = (float) (clone $expenses)->sum('amount');

        $doctorShares = TreatmentPlanItem::with('plan.doctor')
            ->where('is_done', true)
            ->whereYear('done_on', $month->year)->whereMonth('done_on', $month->month)
            ->get()
            ->groupBy(fn ($item) => $item->plan->doctor?->name ?? 'بدون طبيب محدد')
            ->map(fn ($items) => [
                'revenue' => $items->sum('cost'),
                'share' => $items->sum(fn ($i) => $i->doctorShare()),
                'count' => $items->count(),
            ]);

        return view('reports.index', [
            'month' => $month,
            'income' => $income,
            'spent' => $spent,
            'net' => $income - $spent,
            'byMethod' => (clone $payments)->selectRaw('method, SUM(amount) as total')->groupBy('method')->pluck('total', 'method'),
            'byCategory' => (clone $expenses)->selectRaw('category, SUM(amount) as total')->groupBy('category')->pluck('total', 'category'),
            'doctorShares' => $doctorShares,
            'appointmentStatuses' => Appointment::whereYear('starts_at', $month->year)->whereMonth('starts_at', $month->month)
                ->selectRaw('status, COUNT(*) as total')->groupBy('status')->pluck('total', 'status'),
            'newPatients' => Patient::whereYear('created_at', $month->year)->whereMonth('created_at', $month->month)->count(),
            'debtors' => Patient::where('is_archived', false)->get()->map(fn ($p) => ['patient' => $p, 'balance' => $p->balance()])
                ->filter(fn ($row) => $row['balance'] > 0)->sortByDesc('balance')->take(15)->values(),
        ]);
    }
}
