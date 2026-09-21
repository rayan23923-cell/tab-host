@extends('layouts.app')
@section('title', 'المواعيد')
@section('content')
<div class="page-head">
    <h1>المواعيد</h1>
    <div class="actions"><a class="btn btn-primary" href="{{ route('appointments.create', ['date' => $date->toDateString()]) }}"><x-icon name="plus" />موعد جديد</a></div>
</div>
<form class="toolbar" method="get">
    <a class="btn btn-sm" href="{{ route('appointments.index', ['date' => $date->copy()->subDay()->toDateString(), 'doctor_id' => $doctorId, 'status' => $status]) }}">‹ اليوم السابق</a>
    <input type="date" name="date" value="{{ $date->toDateString() }}" aria-label="التاريخ">
    <a class="btn btn-sm" href="{{ route('appointments.index', ['date' => $date->copy()->addDay()->toDateString(), 'doctor_id' => $doctorId, 'status' => $status]) }}">اليوم التالي ›</a>
    <select name="doctor_id" aria-label="الطبيب"><option value="">كل الأطباء</option>@foreach($doctors as $d)<option value="{{ $d->id }}" @selected((string) $doctorId === (string) $d->id)>{{ $d->name }}</option>@endforeach</select>
    <select name="status" aria-label="الحالة"><option value="">كل الحالات</option>@foreach(\App\Models\Appointment::STATUSES as $k => $l)<option value="{{ $k }}" @selected($status === $k)>{{ $l }}</option>@endforeach</select>
    <button class="btn">عرض</button>
</form>
<p class="muted">{{ $date->translatedFormat('l j F Y') }} — {{ $appointments->count() }} موعد</p>
<div class="card table-wrap">
<table class="table">
    <thead><tr><th>الوقت</th><th>المريض</th><th>الطبيب</th><th>السبب</th><th>الحالة</th><th></th></tr></thead>
    <tbody>
    @forelse($appointments as $a)
        <tr>
            <td class="nowrap"><strong>{{ $a->starts_at->format('H:i') }}</strong> <small class="muted">– {{ $a->ends_at->format('H:i') }}</small></td>
            <td><a href="{{ route('patients.show', $a->patient) }}"><strong>{{ $a->patient->name }}</strong></a></td>
            <td>{{ $a->doctor?->name ?? '—' }}</td>
            <td>{{ $a->reason ?: '—' }}</td>
            <td>
                <form method="post" action="{{ route('appointments.status', $a) }}" class="inline">@csrf @method('PATCH')
                    <select name="status" class="s-select s-{{ $a->status }}" data-autosubmit aria-label="حالة الموعد">
                        @foreach(\App\Models\Appointment::STATUSES as $k => $l)<option value="{{ $k }}" @selected($a->status === $k)>{{ $l }}</option>@endforeach
                    </select></form>
            </td>
            <td class="right nowrap">
                <a class="btn btn-sm" href="{{ route('appointments.edit', $a) }}">تعديل</a>
                <form class="inline" method="post" action="{{ route('appointments.destroy', $a) }}" data-confirm="حذف هذا الموعد؟">@csrf @method('DELETE')<button class="btn btn-sm btn-danger-o">حذف</button></form>
            </td>
        </tr>
    @empty <tr><td colspan="6" class="empty">لا توجد مواعيد في هذا اليوم.</td></tr> @endforelse
    </tbody>
</table>
</div>
@endsection
