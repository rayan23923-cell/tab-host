@extends('layouts.app')
@section('title', $user->exists ? 'تعديل مستخدم' : 'مستخدم جديد')
@section('content')
@php $extras = old('extra_permissions', $user->extra_permissions ?? []); @endphp
<div class="page-head"><h1>{{ $user->exists ? 'تعديل: '.$user->name : 'مستخدم جديد' }}</h1></div>
<form method="post" class="card" action="{{ $user->exists ? route('users.update', $user) : route('users.store') }}">
    @csrf @if($user->exists) @method('PUT') @endif
    <div class="form-grid">
        <x-field name="name" label="الاسم" :value="$user->name" required />
        <x-field name="email" label="البريد الإلكتروني (اسم الدخول)" type="email" :value="$user->email" required dir="ltr" />
        <x-select name="role" label="الدور" :options="\App\Support\Permissions::ROLES" :value="$user->role" required />
        <x-field name="specialty" label="التخصص" :value="$user->specialty" />
        <x-field name="phone" label="الهاتف" :value="$user->phone" dir="ltr" />
        @unless($user->exists)
            <x-field name="password" label="كلمة المرور المؤقتة" type="password" required autocomplete="new-password" hint="10 أحرف على الأقل بحروف وأرقام. سيُطلب من المستخدم تغييرها." />
            <x-field name="password_confirmation" label="تأكيد كلمة المرور" type="password" required autocomplete="new-password" />
        @endunless
        <label class="check field"><input type="checkbox" name="is_active" value="1" @checked(old('is_active', $user->is_active ?? true))> الحساب فعّال</label>
    </div>
    <h2 class="sec">صلاحيات إضافية</h2>
    <p class="muted small">الدور يمنح صلاحياته تلقائياً. أضف هنا ما يزيد عن دوره فقط.</p>
    <div class="perm-grid">
        @foreach(\App\Support\Permissions::CLINIC as $key => $label)
            <label class="check"><input type="checkbox" name="extra_permissions[]" value="{{ $key }}" @checked(in_array($key, $extras))> {{ $label }}</label>
        @endforeach
    </div>
    <div class="form-actions"><button class="btn btn-primary">حفظ</button><a class="btn" href="{{ route('users.index') }}">إلغاء</a></div>
</form>
@endsection
