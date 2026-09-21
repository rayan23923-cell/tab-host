<?php

namespace App\Http\Controllers;

use App\Models\ActivityLog;
use App\Models\Patient;
use App\Models\QueueEntry;
use App\Support\ClinicContext;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;

/** The walk-in waiting list of the day: numbered tickets, from waiting to done. */
class QueueController extends Controller
{
    public function index()
    {
        return view('queue.index', [
            'entries' => QueueEntry::with('patient')->whereDate('queue_date', today())->orderBy('number')->get(),
            'patients' => Patient::where('is_archived', false)->orderBy('name')->limit(1000)->get(['id', 'name', 'file_no']),
        ]);
    }

    public function store(Request $request)
    {
        $data = $request->validate(['patient_id' => ['required', ClinicContext::exists('patients')], 'service_type' => 'nullable|string|max:80']);

        $entry = DB::transaction(function () use ($data) {
            $number = (int) QueueEntry::whereDate('queue_date', today())->max('number') + 1;

            return QueueEntry::create($data + ['queue_date' => today(), 'number' => $number, 'status' => 'waiting']);
        });
        ActivityLog::record('queue.add', $entry, 'إضافة المريض إلى الانتظار برقم '.$entry->number);

        return redirect()->route('queue.index')->with('success', 'رقم الانتظار: '.$entry->number);
    }

    public function update(Request $request, QueueEntry $entry)
    {
        $data = $request->validate(['status' => ['required', Rule::in(array_keys(QueueEntry::STATUSES))]]);
        $entry->update($data);

        return back();
    }
}
