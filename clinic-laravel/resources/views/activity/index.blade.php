@extends('layouts.app')
@section('title', 'سجل النشاط')
@section('content')
<div class="page-head"><h1>سجل النشاط</h1></div>
<form class="toolbar" method="get"><input type="search" name="action" value="{{ $action }}" placeholder="نوع العملية مثل login أو patient أو payment" aria-label="بحث"><button class="btn">تصفية</button></form>
<div class="card table-wrap"><table class="table">
    <thead><tr><th>الوقت</th>@if(auth()->user()->isSuperAdmin())<th>العيادة</th>@endif<th>المستخدم</th><th>العملية</th><th>التفاصيل</th><th>العنوان</th></tr></thead>
    <tbody>@forelse($logs as $l)
        <tr><td class="nowrap">{{ $l->created_at?->format('Y/m/d H:i') }}</td>@if(auth()->user()->isSuperAdmin())<td>{{ $l->clinic?->name ?? '—' }}</td>@endif<td>{{ $l->user_name ?? '—' }}</td><td><code>{{ $l->action }}</code></td><td>{{ $l->description }}</td><td dir="ltr" class="ltr-cell">{{ $l->ip }}</td></tr>
    @empty <tr><td colspan="6" class="empty">لا توجد سجلات.</td></tr> @endforelse</tbody></table></div>
{{ $logs->links() }}
@endsection
