@extends('layouts.app')
@section('title', $patient->exists ? 'تعديل بيانات المريض' : 'مريض جديد')
@section('content')
<div class="page-head"><h1>{{ $patient->exists ? 'تعديل: '.$patient->name : 'تسجيل مريض جديد' }}</h1></div>
<form method="post" action="{{ $patient->exists ? route('patients.update', $patient) : route('patients.store') }}" class="card">
    @csrf
    @if($patient->exists) @method('PUT') @endif
    <h2 class="sec">البيانات الشخصية</h2>
    <div class="form-grid">
        <x-field name="name" label="الاسم الكامل" :value="$patient->name" required class="span-2" />
        <x-select name="sex" label="الجنس" :options="['male' => 'ذكر', 'female' => 'أنثى']" :value="$patient->sex" required />
        <x-field name="age" label="العمر" type="number" min="0" max="130" :value="$patient->age" />
        <x-field name="birth_date" label="تاريخ الميلاد" type="date" :value="$patient->birth_date?->toDateString()" />
        <x-field name="phone" label="الهاتف" type="tel" :value="$patient->phone" dir="ltr" />
        <x-field name="email" label="البريد الإلكتروني" type="email" :value="$patient->email" dir="ltr" />
        <x-field name="address" label="العنوان" :value="$patient->address" class="span-2" />
        <x-field name="occupation" label="المهنة" :value="$patient->occupation" />
        <x-select name="marital_status" label="الحالة الاجتماعية" :options="['single' => 'أعزب', 'married' => 'متزوج', 'divorced' => 'مطلق', 'widowed' => 'أرمل']" :value="$patient->marital_status" required />
        <x-field name="referral_doctor" label="الطبيب المحوِّل" :value="$patient->referral_doctor" />
        <x-select name="assigned_doctor_id" label="الطبيب المعالج" :options="$doctors->pluck('name', 'id')->all()" :value="$patient->assigned_doctor_id" placeholder="— غير محدد —" />
        <label class="check field"><input type="checkbox" name="is_pregnant" value="1" @checked(old('is_pregnant', $patient->is_pregnant))> حامل (للمريضات)</label>
    </div>
    <h2 class="sec">التاريخ الطبي</h2>
    <div class="form-grid">
        <x-field name="medical_history" label="التاريخ المرضي" type="textarea" :value="$patient->medical_history" class="span-2" />
        <x-field name="allergies" label="الحساسية" type="textarea" :value="$patient->allergies" />
        <x-field name="drug_sensitivity" label="الحساسية الدوائية" type="textarea" :value="$patient->drug_sensitivity" />
        <x-field name="current_medications" label="الأدوية الحالية" type="textarea" :value="$patient->current_medications" class="span-2" />
    </div>
    <div class="form-actions">
        <button class="btn btn-primary">حفظ</button>
        <a class="btn" href="{{ $patient->exists ? route('patients.show', $patient) : route('patients.index') }}">إلغاء</a>
    </div>
</form>
@endsection
