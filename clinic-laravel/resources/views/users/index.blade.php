@extends('layouts.app')
@section('title', 'المستخدمون')
@section('content')
<div class="page-head"><h1>المستخدمون</h1><div class="actions"><a class="btn btn-primary" href="{{ route('users.create') }}"><x-icon name="plus" />مستخدم جديد</a></div></div>
<div class="card table-wrap"><table class="table">
    <thead><tr><th>الاسم</th><th>البريد</th><th>الدور</th><th>آخر دخول</th><th>الحالة</th><th></th></tr></thead>
    <tbody>@foreach($users as $u)
        <tr class="{{ $u->is_active ? '' : 'done' }}"><td><strong>{{ $u->name }}</strong>@if($u->specialty)<br><small class="muted">{{ $u->specialty }}</small>@endif</td><td dir="ltr" class="ltr-cell">{{ $u->email }}</td><td>{{ $u->roleLabel() }}</td>
            <td>{{ $u->last_login_at?->format('Y/m/d H:i') ?? 'لم يدخل بعد' }}</td><td>{!! $u->is_active ? '<span class="badge s-confirmed">فعّال</span>' : '<span class="badge s-cancelled">معطّل</span>' !!}</td>
            <td class="right nowrap"><a class="btn btn-sm" href="{{ route('users.edit', $u) }}">تعديل</a>
                <form class="inline" method="post" action="{{ route('users.reset-password', $u) }}" data-confirm="إعادة تعيين كلمة مرور {{ $u->name }}؟ ستظهر كلمة مؤقتة مرة واحدة.">@csrf<button class="btn btn-sm">إعادة تعيين كلمة المرور</button></form></td></tr>
    @endforeach</tbody></table></div>
@endsection
