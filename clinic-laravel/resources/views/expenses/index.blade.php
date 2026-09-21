@extends('layouts.app')
@section('title', 'المصروفات')
@section('content')
<div class="page-head"><h1>المصروفات</h1><div class="actions"><a class="btn btn-primary" href="{{ route('expenses.create') }}"><x-icon name="plus" />مصروف جديد</a></div></div>
<form class="toolbar" method="get"><input type="month" name="month" value="{{ $month->format('Y-m') }}" aria-label="الشهر"><button class="btn">عرض</button></form>
<div class="money-row card"><div><small>إجمالي المصروفات في {{ $month->translatedFormat('F Y') }}</small><strong>{{ money($total) }}</strong></div></div>
<div class="card table-wrap"><table class="table">
    <thead><tr><th>التاريخ</th><th>الوصف</th><th>الفئة</th><th>المبلغ</th><th></th></tr></thead>
    <tbody>@forelse($expenses as $e)
        <tr><td>{{ $e->spent_on->format('Y/m/d') }}</td><td>{{ $e->description }}</td><td>{{ \App\Models\Expense::CATEGORIES[$e->category] ?? $e->category }}</td><td><strong>{{ money($e->amount) }}</strong></td>
            <td class="right nowrap"><a class="btn btn-sm" href="{{ route('expenses.edit', $e) }}">تعديل</a>
                <form class="inline" method="post" action="{{ route('expenses.destroy', $e) }}" data-confirm="حذف هذا المصروف؟">@csrf @method('DELETE')<button class="btn btn-sm btn-danger-o">حذف</button></form></td></tr>
    @empty <tr><td colspan="5" class="empty">لا توجد مصروفات في هذا الشهر.</td></tr> @endforelse</tbody></table></div>
@endsection
