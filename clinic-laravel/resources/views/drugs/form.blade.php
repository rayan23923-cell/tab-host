@extends('layouts.app')
@section('title', $drug->exists ? 'تعديل دواء' : 'دواء جديد')
@section('content')
<div class="page-head"><h1>{{ $drug->exists ? 'تعديل الدواء' : 'دواء جديد' }}</h1></div>
<form method="post" class="card narrow" action="{{ $drug->exists ? route('drugs.update', $drug) : route('drugs.store') }}">
    @csrf @if($drug->exists) @method('PUT') @endif
    <x-field name="name" label="اسم الدواء" :value="$drug->name" required />
    <x-field name="category" label="الفئة" :value="$drug->category" />
    <x-field name="instructions" label="تعليمات افتراضية" :value="$drug->instructions" />
    <label class="check"><input type="checkbox" name="pregnancy_warning" value="1" @checked(old('pregnancy_warning', $drug->pregnancy_warning))> تحذير للحوامل</label>
    <label class="check"><input type="checkbox" name="is_active" value="1" @checked(old('is_active', $drug->is_active ?? true))> فعّال</label>
    <div class="form-actions"><button class="btn btn-primary">حفظ</button><a class="btn" href="{{ route('drugs.index') }}">إلغاء</a></div>
</form>
@endsection
