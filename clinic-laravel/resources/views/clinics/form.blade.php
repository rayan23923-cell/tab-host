@extends('layouts.app')
@section('title', $clinic->exists ? 'تعديل عيادة' : 'عيادة جديدة')
@section('content')
<div class="page-head"><h1>{{ $clinic->exists ? 'تعديل: '.$clinic->name : 'عيادة جديدة' }}</h1></div>
<form method="post" class="card" action="{{ $clinic->exists ? route('clinics.update', $clinic) : route('clinics.store') }}">
    @csrf @if($clinic->exists) @method('PUT') @endif
    <h2 class="sec">بيانات العيادة</h2>
    <div class="form-grid">
        <x-field name="name" label="اسم العيادة" :value="$clinic->name" required class="span-2" />
        <x-field name="phone" label="الهاتف" :value="$clinic->phone" dir="ltr" />
        <x-field name="address" label="العنوان" :value="$clinic->address" class="span-2" />
        <x-field name="notes" label="ملاحظات داخلية (لا تظهر للعيادة)" type="textarea" :value="$clinic->notes" class="span-3" />
    </div>
    <h2 class="sec">سيرفر التابلت</h2>
    <p class="muted small">كل عيادة تعمل على سيرفرها الخاص داخل تابلت العيادة. اكتب عنوانه العام (مثل <span dir="ltr">https://azoclinic.duckdns.org:8443</span>) ليفحص الموقع اتصاله. اتركه فارغاً إن لم يكن متاحاً على الإنترنت.</p>
    <div class="form-grid">
        <x-field name="server_url" label="عنوان السيرفر" :value="$clinic->server_url" dir="ltr" placeholder="https://" class="span-3" />
    </div>
    @unless($clinic->exists)
        <h2 class="sec">مدير العيادة</h2>
        <p class="muted small">يدير مستخدمي عيادته وإعداداتها. تُنشأ له كلمة مرور مؤقتة يغيّرها عند أول دخول.</p>
        <div class="form-grid">
            <x-field name="admin_name" label="اسم المدير" required />
            <x-field name="admin_email" label="بريد المدير (اسم الدخول)" type="email" required dir="ltr" />
            <div></div>
            <x-field name="admin_password" label="كلمة المرور المؤقتة" type="password" required autocomplete="new-password" hint="10 أحرف على الأقل بحروف وأرقام." />
            <x-field name="admin_password_confirmation" label="تأكيد كلمة المرور" type="password" required autocomplete="new-password" />
        </div>
    @endunless
    <div class="form-actions"><button class="btn btn-primary">حفظ</button><a class="btn" href="{{ route('clinics.index') }}">إلغاء</a></div>
</form>
@endsection
