<?php

namespace App\Http\Controllers;

use App\Models\ActivityLog;
use App\Models\Patient;
use App\Models\Payment;
use App\Models\Setting;
use App\Support\ClinicContext;
use Illuminate\Http\Request;
use Illuminate\Validation\Rule;

class PaymentController extends Controller
{
    public function store(Request $request, Patient $patient)
    {
        $data = $request->validate([
            'amount' => 'required|numeric|gt:0|max:1000000000',
            'currency' => 'required|in:IQD,USD',
            'exchange_rate' => 'nullable|numeric|gt:0|max:100000',
            'method' => 'required|in:cash,card,transfer',
            'paid_on' => 'required|date|before_or_equal:today',
            'notes' => 'nullable|string|max:255',
            'treatment_plan_id' => ['nullable', ClinicContext::exists('treatment_plans')->where('patient_id', $patient->id)],
        ]);

        $rate = (float) ($data['exchange_rate'] ?? Setting::get('usd_rate', '1500'));
        $isUsd = $data['currency'] === 'USD';

        $payment = $patient->payments()->create([
            'treatment_plan_id' => $data['treatment_plan_id'] ?? null,
            // Balances are always kept in dinar; a dollar payment stores what it was worth at the entered rate.
            'amount' => $isUsd ? round($data['amount'] * $rate, 2) : $data['amount'],
            'currency' => $data['currency'],
            'exchange_rate' => $isUsd ? $rate : null,
            'original_amount' => $isUsd ? $data['amount'] : null,
            'method' => $data['method'],
            'paid_on' => $data['paid_on'],
            'notes' => $data['notes'] ?? null,
            'received_by' => $request->user()->id,
        ]);
        ActivityLog::record('payment.create', $payment, 'دفعة '.money($payment->amount).' من '.$patient->name);

        return back()->with('success', 'تم تسجيل الدفعة: '.money($payment->amount));
    }

    public function receipt(Payment $payment)
    {
        $payment->load(['patient', 'plan', 'receiver']);

        return view('payments.receipt', ['payment' => $payment, 'balance' => $payment->patient->balance()]);
    }

    public function destroy(Payment $payment)
    {
        $patient = $payment->patient;
        ActivityLog::record('payment.delete', $payment, 'حذف دفعة '.money($payment->amount).' للمريض '.$patient->name);
        $payment->delete();

        return redirect()->to(route('patients.show', $patient).'#billing')->with('success', 'تم حذف الدفعة.');
    }
}
