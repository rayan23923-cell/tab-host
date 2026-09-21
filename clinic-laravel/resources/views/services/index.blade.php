@extends('layouts.app')
@section('title', 'الخدمات والأسعار')
@section('content')
<div class="page-head"><h1>الخدمات والأسعار</h1><div class="actions"><a class="btn btn-primary" href="{{ route('services.create') }}"><x-icon name="plus" />خدمة جديدة</a></div></div>
<div class="card table-wrap"><table class="table">
    <thead><tr><th>الخدمة</th><th>السعر</th><th>التكلفة</th><th>نسبة الطبيب</th><th></th></tr></thead>
    <tbody>@forelse($services as $s)
        <tr class="{{ $s->is_active ? '' : 'done' }}"><td><strong>{{ $s->name }}</strong></td><td>{{ money($s->cost) }}</td><td>{{ money($s->expense) }}</td><td>{{ (float) $s->doctor_percentage }}%</td>
            <td class="right nowrap"><a class="btn btn-sm" href="{{ route('services.edit', $s) }}">تعديل</a>
                <form class="inline" method="post" action="{{ route('services.destroy', $s) }}" data-confirm="حذف هذه الخدمة؟">@csrf @method('DELETE')<button class="btn btn-sm btn-danger-o">حذف</button></form></td></tr>
    @empty <tr><td colspan="5" class="empty">لا توجد خدمات. أضف الخدمات لتسهيل إنشاء خطط العلاج.</td></tr> @endforelse</tbody></table></div>
@endsection
