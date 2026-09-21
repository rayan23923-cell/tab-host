@extends('layouts.app')
@section('title', 'العيادات')
@section('content')
<div class="page-head">
    <div><h1>العيادات</h1><p class="muted">كل عيادة مستقلة بمستخدميها وبياناتها. التعطيل يمنع موظفي العيادة من الدخول دون حذف أي شيء.</p></div>
    <div class="actions">
        @if($clinics->whereNotNull('server_url')->count())
            <form class="inline" method="post" action="{{ route('clinics.servers.check-all') }}">@csrf<button class="btn">فحص كل السيرفرات</button></form>
        @endif
        <a class="btn btn-primary" href="{{ route('clinics.create') }}"><x-icon name="plus" />عيادة جديدة</a></div>
</div>
<div class="stats">
    <div class="stat"><span class="stat-n">{{ $clinics->count() }}</span><span class="stat-l">عيادة</span></div>
    <div class="stat stat-money"><span class="stat-n">{{ $clinics->where('is_active', true)->count() }}</span><span class="stat-l">فعّالة</span></div>
    <div class="stat {{ $clinics->where('is_active', false)->count() ? 'stat-bad' : '' }}"><span class="stat-n">{{ $clinics->where('is_active', false)->count() }}</span><span class="stat-l">معطّلة</span></div>
</div>
@php $srvBadge = ['online' => ['s-confirmed', 'متصل'], 'offline' => ['s-cancelled', 'غير متصل'], 'error' => ['s-cancelled', 'خطأ']]; @endphp
<div class="card table-wrap"><table class="table">
    <thead><tr><th>العيادة</th><th>الموظفون</th><th>المرضى</th><th>آخر نشاط</th><th>السيرفر</th><th>الحالة</th><th></th></tr></thead>
    <tbody>@forelse($clinics as $c)
        @php $s = $stats[$c->id]; @endphp
        <tr class="{{ $c->is_active ? '' : 'done' }}">
            <td><a href="{{ route('clinics.show', $c) }}"><strong>{{ $c->name }}</strong></a>@if($c->phone)<br><small class="muted" dir="ltr">{{ $c->phone }}</small>@endif</td>
            <td>{{ $s['users'] }}</td><td>{{ $s['patients'] }}</td>
            <td>{{ $s['last_activity'] ? \Illuminate\Support\Carbon::parse($s['last_activity'])->format('Y/m/d H:i') : '—' }}</td>
            <td>@if($c->server_url && $c->server_status)<span class="badge {{ $srvBadge[$c->server_status][0] }}" title="{{ $c->server_message }}">{{ $srvBadge[$c->server_status][1] }}</span>@elseif($c->server_url)<span class="muted small">لم يُفحص</span>@else<span class="muted small">—</span>@endif</td>
            <td>{!! $c->is_active ? '<span class="badge s-confirmed">فعّالة</span>' : '<span class="badge s-cancelled">معطّلة</span>' !!}</td>
            <td class="right nowrap"><a class="btn btn-sm" href="{{ route('clinics.show', $c) }}">التفاصيل</a>
                <form class="inline" method="post" action="{{ route('clinics.toggle', $c) }}" data-confirm="{{ $c->is_active ? 'تعطيل عيادة «'.$c->name.'»؟ لن يستطيع موظفوها الدخول.' : 'تفعيل عيادة «'.$c->name.'»؟' }}">@csrf
                    <button class="btn btn-sm {{ $c->is_active ? 'btn-danger-o' : 'btn-primary' }}">{{ $c->is_active ? 'تعطيل' : 'تفعيل' }}</button></form></td>
        </tr>
    @empty <tr><td colspan="7" class="empty">لا توجد عيادات. أضف أول عيادة.</td></tr> @endforelse</tbody></table></div>
@endsection
