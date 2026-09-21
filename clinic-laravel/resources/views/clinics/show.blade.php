@extends('layouts.app')
@section('title', $clinic->name)
@section('content')
<div class="page-head">
    <div><h1>{{ $clinic->name }} {!! $clinic->is_active ? '<span class="badge s-confirmed">فعّالة</span>' : '<span class="badge s-cancelled">معطّلة</span>' !!}</h1>
        <p class="muted">أُنشئت {{ $clinic->created_at->format('Y/m/d') }} @if($clinic->address) — {{ $clinic->address }} @endif @if($clinic->phone) — <span dir="ltr">{{ $clinic->phone }}</span> @endif</p></div>
    <div class="actions"><a class="btn" href="{{ route('clinics.edit', $clinic) }}">تعديل البيانات</a>
        @if($clinic->is_active)
            <form method="post" action="{{ route('clinics.toggle', $clinic) }}" class="inline-form-row" data-confirm="تعطيل هذه العيادة؟ لن يستطيع موظفوها الدخول وتُنهى جلساتهم، وتبقى بياناتها محفوظة.">@csrf
                <input name="reason" placeholder="سبب التعطيل (اختياري)" aria-label="سبب التعطيل" maxlength="255"><button class="btn btn-danger-o">تعطيل العيادة</button></form>
        @else
            <form method="post" action="{{ route('clinics.toggle', $clinic) }}" data-confirm="تفعيل هذه العيادة؟">@csrf<button class="btn btn-primary">تفعيل العيادة</button></form>
        @endif
    </div>
</div>
@unless($clinic->is_active)
    <div class="flash flash-bad">العيادة معطّلة منذ {{ $clinic->deactivated_at?->format('Y/m/d H:i') }}@if($clinic->deactivation_reason) — السبب: {{ $clinic->deactivation_reason }}@endif</div>
@endunless
<div class="stats">
    <div class="stat"><span class="stat-n">{{ $stats['users'] }}</span><span class="stat-l">موظف</span></div>
    <div class="stat"><span class="stat-n">{{ $stats['patients'] }}</span><span class="stat-l">مريض</span></div>
    <div class="stat"><span class="stat-n">{{ $stats['appointments'] }}</span><span class="stat-l">موعد</span></div>
    <div class="stat"><span class="stat-n" style="font-size:1.1rem">{{ $stats['last_activity'] ? \Illuminate\Support\Carbon::parse($stats['last_activity'])->format('Y/m/d H:i') : '—' }}</span><span class="stat-l">آخر نشاط</span></div>
</div>
@php $srvBadge = ['online' => ['s-confirmed', 'متصل'], 'offline' => ['s-cancelled', 'غير متصل'], 'error' => ['s-cancelled', 'خطأ']]; @endphp
<div class="card">
    <h2>سيرفر التابلت</h2>
    @if($clinic->server_url)
        <p><span dir="ltr" class="ltr-cell">{{ $clinic->server_url }}</span>
            @if($clinic->server_status) <span class="badge {{ $srvBadge[$clinic->server_status][0] }}">{{ $srvBadge[$clinic->server_status][1] }}</span> @endif</p>
        @if($clinic->server_checked_at)
            <p class="muted small">{{ $clinic->server_message }} — آخر فحص {{ $clinic->server_checked_at->format('Y/m/d H:i') }}@if($clinic->server_latency_ms) ({{ $clinic->server_latency_ms }} م.ث)@endif
                @if($clinic->server_online_at && $clinic->server_status !== 'online') — آخر مرة كان متصلاً: {{ $clinic->server_online_at->format('Y/m/d H:i') }}@endif</p>
        @else <p class="muted small">لم يُفحص بعد.</p> @endif
        <form class="inline" method="post" action="{{ route('clinics.server.check', $clinic) }}">@csrf<button class="btn btn-sm">فحص الاتصال الآن</button></form>
    @else
        <p class="muted">لم يُسجَّل عنوان سيرفر. أضفه من «تعديل البيانات» ليتمكن الموقع من فحص اتصال تابلت العيادة.</p>
    @endif
</div>
@if($clinic->notes)<div class="card"><h2>ملاحظات داخلية</h2><p class="prose">{{ $clinic->notes }}</p></div>@endif
<div class="card table-wrap"><table class="table">
    <thead><tr><th>الموظف</th><th>البريد</th><th>الدور</th><th>آخر دخول</th><th>الحالة</th><th></th></tr></thead>
    <tbody>@foreach($users as $u)
        <tr class="{{ $u->is_active ? '' : 'done' }}"><td><strong>{{ $u->name }}</strong></td><td dir="ltr" class="ltr-cell">{{ $u->email }}</td><td>{{ $u->roleLabel() }}</td>
            <td>{{ $u->last_login_at?->format('Y/m/d H:i') ?? 'لم يدخل بعد' }}</td><td>{!! $u->is_active ? '<span class="badge s-confirmed">فعّال</span>' : '<span class="badge s-cancelled">معطّل</span>' !!}</td>
            <td class="right">@if($u->role === 'admin')<form class="inline" method="post" action="{{ route('clinics.admins.reset', [$clinic, $u->id]) }}" data-confirm="إعادة تعيين كلمة مرور {{ $u->name }}؟">@csrf<button class="btn btn-sm">إعادة تعيين كلمة المرور</button></form>@endif</td></tr>
    @endforeach</tbody></table></div>
<p class="muted small">للحفاظ على خصوصية المرضى لا يعرض المدير العام أي سجل مريض، ولا يمكنه فتح بيانات العيادة.</p>
@endsection
