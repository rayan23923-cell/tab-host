@extends('layouts.app')
@section('title', 'تغيير كلمة المرور')
@section('content')
<div class="page-head"><h1>تغيير كلمة المرور</h1></div>
<div class="card narrow">
    @if(auth()->user()->must_change_password)<div class="flash flash-warn">يجب تغيير كلمة المرور المؤقتة قبل استخدام النظام.</div>@endif
    <form method="post" action="{{ route('account.password.update') }}">
        @csrf @method('PUT')
        <x-field name="current_password" label="كلمة المرور الحالية" type="password" required autocomplete="current-password" />
        <x-field name="password" label="كلمة المرور الجديدة" type="password" required autocomplete="new-password" hint="10 أحرف على الأقل، تحتوي حروفاً وأرقاماً." />
        <x-field name="password_confirmation" label="تأكيد كلمة المرور الجديدة" type="password" required autocomplete="new-password" />
        <button class="btn btn-primary">حفظ كلمة المرور</button>
    </form>
</div>
@endsection
