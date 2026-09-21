@extends('layouts.app')
@section('title', 'المرضى')
@section('content')
<div class="page-head">
    <h1>{{ $archived ? 'المرضى المؤرشفون' : 'المرضى' }}</h1>
    <div class="actions">
        <a class="btn" href="{{ route('patients.index', ['archived' => $archived ? 0 : 1]) }}">{{ $archived ? 'المرضى الحاليون' : 'المؤرشفون' }}</a>
        @can('patients.create')<a class="btn btn-primary" href="{{ route('patients.create') }}"><x-icon name="plus" />مريض جديد</a>@endcan
    </div>
</div>
<form class="toolbar" method="get">
    <input type="hidden" name="archived" value="{{ (int) $archived }}">
    <input type="search" name="q" value="{{ $q }}" placeholder="الاسم أو الهاتف أو رقم الملف" aria-label="بحث">
    <button class="btn">بحث</button>
</form>
<div class="card table-wrap">
    <table class="table">
        <thead><tr><th>رقم الملف</th><th>الاسم</th><th>العمر</th><th>الهاتف</th><th>الطبيب</th><th></th></tr></thead>
        <tbody>
        @forelse($patients as $p)
            <tr>
                <td><code>{{ $p->file_no }}</code></td>
                <td><a href="{{ route('patients.show', $p) }}"><strong>{{ $p->name }}</strong></a></td>
                <td>{{ $p->age ?? '—' }}</td>
                <td dir="ltr" class="ltr-cell">{{ $p->phone ?: '—' }}</td>
                <td>{{ $p->assignedDoctor?->name ?? '—' }}</td>
                <td class="right"><a class="btn btn-sm" href="{{ route('patients.show', $p) }}">فتح الملف</a></td>
            </tr>
        @empty
            <tr><td colspan="6" class="empty">لا يوجد مرضى مطابقون.</td></tr>
        @endforelse
        </tbody>
    </table>
</div>
{{ $patients->links() }}
@endsection
