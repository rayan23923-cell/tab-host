@extends('layouts.app')
@section('title', 'وصفة جديدة')
@section('content')
<div class="page-head"><h1>وصفة طبية — {{ $patient->name }}</h1></div>
@if($patient->allergies || $patient->drug_sensitivity)<div class="flash flash-bad"><strong>حساسية:</strong> {{ collect([$patient->allergies, $patient->drug_sensitivity])->filter()->join(' — ') }}</div>@endif
@if($patient->is_pregnant)<div class="flash flash-warn">المريضة حامل: تجنّب الأدوية المؤشّر عليها بتحذير الحمل.</div>@endif
<form method="post" action="{{ route('prescriptions.store', $patient) }}" class="card" data-rx-form>
    @csrf
    <div class="form-grid">
        <x-field name="prescribed_on" label="التاريخ" type="date" :value="today()->toDateString()" required />
        <x-select name="doctor_id" label="الطبيب" :options="$doctors->pluck('name', 'id')->all()" :value="auth()->user()->isDoctor() ? auth()->id() : null" placeholder="— غير محدد —" />
    </div>
    <datalist id="drug-list">@foreach($drugs as $d)<option value="{{ $d->name }}">{{ $d->instructions }}@if($d->pregnancy_warning) ⚠ حمل @endif</option>@endforeach</datalist>
    <div data-rows="rx-item-tpl" class="rows"></div>
    <button type="button" class="btn btn-sm" data-add-row="rx-item-tpl">+ إضافة دواء</button>
    <x-field name="notes" label="ملاحظات" type="textarea" />
    <div class="form-actions"><button class="btn btn-primary">حفظ وعرض للطباعة</button><a class="btn" href="{{ route('patients.show', $patient) }}#prescriptions">إلغاء</a></div>
    <template id="rx-item-tpl">
        <div class="row-grid rx-row">
            <input name="items[__i__][drug_name]" list="drug-list" placeholder="اسم الدواء" required aria-label="اسم الدواء">
            <input name="items[__i__][dose]" placeholder="الجرعة" aria-label="الجرعة">
            <input name="items[__i__][frequency]" placeholder="عدد المرات" aria-label="عدد المرات">
            <input name="items[__i__][duration]" placeholder="المدة" aria-label="المدة">
            <input name="items[__i__][instructions]" placeholder="تعليمات" aria-label="تعليمات">
            <button type="button" class="btn btn-sm btn-danger-o" data-remove-row aria-label="حذف">×</button>
        </div>
    </template>
</form>
@endsection
