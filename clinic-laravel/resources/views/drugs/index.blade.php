@extends('layouts.app')
@section('title', 'الأدوية')
@section('content')
<div class="page-head"><h1>قائمة الأدوية</h1><div class="actions"><a class="btn btn-primary" href="{{ route('drugs.create') }}"><x-icon name="plus" />دواء جديد</a></div></div>
<form class="toolbar" method="get"><input type="search" name="q" value="{{ $q }}" placeholder="بحث عن دواء" aria-label="بحث"><button class="btn">بحث</button></form>
<div class="card table-wrap"><table class="table">
    <thead><tr><th>الدواء</th><th>الفئة</th><th>التعليمات</th><th>الحمل</th><th></th></tr></thead>
    <tbody>@forelse($drugs as $d)
        <tr class="{{ $d->is_active ? '' : 'done' }}"><td><strong>{{ $d->name }}</strong></td><td>{{ $d->category ?: '—' }}</td><td>{{ $d->instructions ?: '—' }}</td><td>{!! $d->pregnancy_warning ? '<span class="badge s-cancelled">تحذير</span>' : '—' !!}</td>
            <td class="right nowrap"><a class="btn btn-sm" href="{{ route('drugs.edit', $d) }}">تعديل</a>
                <form class="inline" method="post" action="{{ route('drugs.destroy', $d) }}" data-confirm="حذف هذا الدواء؟">@csrf @method('DELETE')<button class="btn btn-sm btn-danger-o">حذف</button></form></td></tr>
    @empty <tr><td colspan="5" class="empty">لا توجد أدوية.</td></tr> @endforelse</tbody></table></div>
{{ $drugs->links() }}
@endsection
