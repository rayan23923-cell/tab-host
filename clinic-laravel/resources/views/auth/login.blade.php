@extends('layouts.guest')
@section('title', 'تسجيل الدخول')
@section('content')
<div class="login">
    <section class="login-brand">
        <span class="brand-mark big"><x-icon name="tooth" /></span>
        <h1>{{ clinic('clinic_name') }}</h1>
        <p>نظام متكامل لإدارة العيادة: ملفات المرضى، مخطط الأسنان، المواعيد، خطط العلاج والحسابات، والوصفات الطبية.</p>
        <ul>
            <li>سجل سريري كامل لكل مريض</li>
            <li>صلاحيات حسب دور كل موظف</li>
            <li>حماية من التخمين وتسجيل لكل عملية</li>
        </ul>
    </section>
    <section class="login-card">
        <h2>تسجيل الدخول</h2>
        <p class="muted">أدخل بيانات حسابك للمتابعة.</p>
        @if($errors->any())<div class="flash flash-bad" role="alert">{{ $errors->first() }}</div>@endif
        <form method="post" action="{{ route('login.store') }}" autocomplete="on">
            @csrf
            <div class="field">
                <label for="email">البريد الإلكتروني</label>
                <input id="email" type="email" name="email" value="{{ old('email') }}" required autofocus autocomplete="username" dir="ltr">
            </div>
            <div class="field">
                <label for="password">كلمة المرور</label>
                <div class="pw">
                    <input id="password" type="password" name="password" required autocomplete="current-password" dir="ltr">
                    <button type="button" class="pw-toggle" data-toggle-password="password" aria-label="إظهار كلمة المرور">إظهار</button>
                </div>
            </div>
            <label class="check"><input type="checkbox" name="remember" value="1"> تذكرني على هذا الجهاز</label>
            <button class="btn btn-primary btn-block" type="submit">دخول</button>
        </form>
        <p class="muted small">للحفاظ على الأمان يُقفل الدخول مؤقتاً بعد عدة محاولات خاطئة.</p>
    </section>
</div>
@endsection
