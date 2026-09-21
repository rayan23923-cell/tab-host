@extends('layouts.app')
@section('title', $appointment->exists ? 'تعديل موعد' : 'موعد جديد')
@section('content')
<div class="page-head"><h1>{{ $appointment->exists ? 'تعديل الموعد' : 'حجز موعد جديد' }}</h1></div>
<form method="post" class="card" action="{{ $appointment->exists ? route('appointments.update', $appointment) : route('appointments.store') }}">
    @csrf
    @if($appointment->exists) @method('PUT') @endif
    <div class="form-grid">
        <x-select name="patient_id" label="المريض" :options="$patients->mapWithKeys(fn ($p) => [$p->id => $p->name.' — '.$p->file_no])->all()" :value="$appointment->patient_id" required placeholder="— اختر المريض —" class="span-2" />
        <x-select name="doctor_id" label="الطبيب" :options="$doctors->pluck('name', 'id')->all()" :value="$appointment->doctor_id" placeholder="— بدون طبيب محدد —" />
        <x-field name="starts_at" label="التاريخ والوقت" type="datetime-local" :value="$appointment->starts_at?->format('Y-m-d\TH:i')" required />
        <x-field name="duration" label="المدة (دقيقة)" type="number" min="5" max="480" :value="$minutes" required />
        <x-select name="status" label="الحالة" :options="\App\Models\Appointment::STATUSES" :value="$appointment->status" required />
        <x-field name="room" label="الغرفة" :value="$appointment->room" />
        <x-field name="reason" label="سبب الزيارة" :value="$appointment->reason" class="span-2" />
        <x-field name="notes" label="ملاحظات" type="textarea" :value="$appointment->notes" class="span-2" />
    </div>
    <div class="form-actions"><button class="btn btn-primary">حفظ</button><a class="btn" href="{{ route('appointments.index') }}">إلغاء</a></div>
</form>
@endsection
