@extends('layouts.app')
@section('title', $service->exists ? 'تعديل خدمة' : 'خدمة جديدة')
@section('content')
<div class="page-head"><h1>{{ $service->exists ? 'تعديل الخدمة' : 'خدمة جديدة' }}</h1></div>
<form method="post" class="card narrow" action="{{ $service->exists ? route('services.update', $service) : route('services.store') }}">
    @csrf @if($service->exists) @method('PUT') @endif
    <x-field name="name" label="اسم الخدمة" :value="$service->name" required />
    <x-field name="cost" label="السعر على المريض (د.ع)" type="number" step="any" min="0" :value="$service->cost" required />
    <x-field name="expense" label="تكلفة العيادة (د.ع)" type="number" step="any" min="0" :value="$service->expense" hint="مواد ومختبر وغيرها؛ تُخصم قبل حساب حصة الطبيب." />
    <x-field name="doctor_percentage" label="نسبة الطبيب %" type="number" step="any" min="0" max="100" :value="$service->doctor_percentage" />
    <label class="check"><input type="checkbox" name="is_active" value="1" @checked(old('is_active', $service->is_active ?? true))> فعّالة</label>
    <div class="form-actions"><button class="btn btn-primary">حفظ</button><a class="btn" href="{{ route('services.index') }}">إلغاء</a></div>
</form>
@endsection
