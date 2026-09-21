@extends('layouts.app')
@section('title', 'وصفة طبية')
@section('content')
<div class="page-head no-print"><h1>وصفة طبية</h1>
    <div class="actions"><button class="btn btn-primary" data-print><x-icon name="print" />طباعة</button>
        <form method="post" action="{{ route('prescriptions.destroy', $prescription) }}" data-confirm="حذف هذه الوصفة؟">@csrf @method('DELETE')<button class="btn btn-danger-o">حذف</button></form></div></div>
<div class="paper">
    <header class="paper-head"><h1>{{ clinic('clinic_name') }}</h1><p>{{ clinic('clinic_address') }} @if(clinic('clinic_phone')) — {{ clinic('clinic_phone') }}@endif</p></header>
    <table class="kv inline-kv">
        <tr><th>المريض</th><td>{{ $prescription->patient->name }} ({{ $prescription->patient->file_no }})</td><th>التاريخ</th><td>{{ $prescription->prescribed_on->format('Y/m/d') }}</td></tr>
        <tr><th>العمر</th><td>{{ $prescription->patient->age ?? '—' }}</td><th>الطبيب</th><td>{{ $prescription->doctor?->name ?? '—' }}</td></tr>
    </table>
    <p class="rx-mark">Rx</p>
    <ol class="rx-list">
        @foreach($prescription->items as $it)
            <li><strong>{{ $it->drug_name }}</strong> @if($it->dose) — {{ $it->dose }}@endif @if($it->frequency) — {{ $it->frequency }}@endif @if($it->duration) — {{ $it->duration }}@endif
                @if($it->instructions)<br><small>{{ $it->instructions }}</small>@endif</li>
        @endforeach
    </ol>
    @if($prescription->notes)<p class="prose">{{ $prescription->notes }}</p>@endif
    <footer class="paper-foot">{{ clinic('prescription_footer') }}</footer>
</div>
@endsection
