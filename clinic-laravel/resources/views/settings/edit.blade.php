@extends('layouts.app')
@section('title', 'الإعدادات')
@section('content')
<div class="page-head"><h1>إعدادات العيادة</h1></div>
<form method="post" action="{{ route('settings.update') }}" class="card narrow">
    @csrf @method('PUT')
    <x-field name="clinic_name" label="اسم العيادة" :value="clinic('clinic_name')" required />
    <x-field name="clinic_phone" label="هاتف العيادة" :value="clinic('clinic_phone')" />
    <x-field name="clinic_address" label="العنوان" :value="clinic('clinic_address')" />
    <x-field name="prescription_footer" label="نص أسفل الوصفة" :value="clinic('prescription_footer')" />
    <x-field name="default_appointment_minutes" label="مدة الموعد الافتراضية (دقيقة)" type="number" min="5" max="240" :value="clinic('default_appointment_minutes')" required />
    <x-field name="usd_rate" label="سعر الدولار (دينار)" type="number" step="any" :value="clinic('usd_rate')" required hint="السعر المقترح عند تسجيل دفعة بالدولار." />
    <div class="form-actions"><button class="btn btn-primary">حفظ الإعدادات</button></div>
</form>
@endsection
