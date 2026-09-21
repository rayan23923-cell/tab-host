@extends('layouts.guest')
@section('title', 'إيصال دفع')
@section('content')
<div class="paper">
    <header class="paper-head"><h1>{{ clinic('clinic_name') }}</h1><p>{{ clinic('clinic_address') }} @if(clinic('clinic_phone')) — {{ clinic('clinic_phone') }}@endif</p></header>
    <h2 class="center">إيصال استلام رقم {{ $payment->id }}</h2>
    <table class="kv">
        <tr><th>التاريخ</th><td>{{ $payment->paid_on->format('Y/m/d') }}</td></tr>
        <tr><th>استلمنا من</th><td>{{ $payment->patient->name }} ({{ $payment->patient->file_no }})</td></tr>
        <tr><th>المبلغ</th><td><strong>{{ money($payment->amount) }}</strong>@if($payment->currency === 'USD') ({{ number_format($payment->original_amount, 2) }} دولار بسعر {{ (float) $payment->exchange_rate }})@endif</td></tr>
        <tr><th>طريقة الدفع</th><td>{{ \App\Models\Payment::METHODS[$payment->method] }}</td></tr>
        @if($payment->plan)<tr><th>عن خطة</th><td>{{ $payment->plan->title }}</td></tr>@endif
        @if($payment->notes)<tr><th>ملاحظات</th><td>{{ $payment->notes }}</td></tr>@endif
        <tr><th>المتبقي على المريض</th><td>{{ money($balance) }}</td></tr>
        <tr><th>المستلم</th><td>{{ $payment->receiver?->name ?? '—' }}</td></tr>
    </table>
    <p class="center no-print"><button class="btn btn-primary" data-print>طباعة</button></p>
</div>
@endsection
