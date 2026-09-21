@extends('layouts.app')
@section('title', $plan->title)
@section('content')
<div class="page-head">
    <div><h1>{{ $plan->title }}</h1><p class="muted"><a href="{{ route('patients.show', $plan->patient) }}#billing">{{ $plan->patient->name }}</a> · {{ $plan->planned_on->format('Y/m/d') }} · {{ $plan->doctor?->name ?? 'بدون طبيب' }}</p></div>
    <div class="actions"><span class="badge p-{{ $plan->status }}">{{ \App\Models\TreatmentPlan::STATUSES[$plan->status] }}</span>
        <button class="btn" data-print><x-icon name="print" />طباعة</button></div>
</div>
<div class="card">
    <div class="money-row">
        <div><small>الإجمالي</small><strong>{{ money($plan->total()) }}</strong></div>
        <div><small>المدفوع على الخطة</small><strong>{{ money($plan->paid()) }}</strong></div>
        <div><small>المتبقي</small><strong class="{{ $plan->remaining() > 0 ? 'late' : 'ok' }}">{{ money($plan->remaining()) }}</strong></div>
    </div>
    <table class="table">
        <thead><tr><th>تم</th><th>البند</th><th>السن</th><th>السعر</th><th>حصة الطبيب</th></tr></thead>
        <tbody>
        @foreach($plan->items as $item)
            <tr class="{{ $item->is_done ? 'done' : '' }}">
                <td>@can('plans.manage')<form method="post" action="{{ route('plans.items.toggle', $item) }}">@csrf @method('PATCH')<button class="check-btn" aria-label="تبديل الإنجاز">{{ $item->is_done ? '☑' : '☐' }}</button></form>@else{{ $item->is_done ? '✓' : '' }}@endcan</td>
                <td>{{ $item->name }}</td><td>{{ $item->tooth_id ?: '—' }}</td><td>{{ money($item->cost) }}</td><td>{{ $item->doctor_percentage ? money($item->doctorShare()).' ('.(float) $item->doctor_percentage.'%)' : '—' }}</td>
            </tr>
        @endforeach
        </tbody>
    </table>
    @if($plan->notes)<h3>ملاحظات</h3><p class="prose">{{ $plan->notes }}</p>@endif
</div>
@can('plans.manage')
<div class="card">
    <h2>إدارة الخطة</h2>
    <form method="post" action="{{ route('plans.update', $plan) }}" class="form-grid">
        @csrf @method('PATCH')
        <x-select name="status" label="الحالة" :options="\App\Models\TreatmentPlan::STATUSES" :value="$plan->status" required />
        <x-field name="notes" label="ملاحظات" type="textarea" :value="$plan->notes" class="span-2" />
        <div class="form-actions span-3"><button class="btn btn-primary">حفظ</button></div>
    </form>
    <form method="post" action="{{ route('plans.destroy', $plan) }}" data-confirm="حذف هذه الخطة نهائياً؟">@csrf @method('DELETE')<button class="btn btn-danger-o">حذف الخطة</button></form>
</div>
@endcan
@endsection
