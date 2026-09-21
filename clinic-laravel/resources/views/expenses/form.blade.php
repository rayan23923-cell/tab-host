@extends('layouts.app')
@section('title', $expense->exists ? 'تعديل مصروف' : 'مصروف جديد')
@section('content')
<div class="page-head"><h1>{{ $expense->exists ? 'تعديل المصروف' : 'مصروف جديد' }}</h1></div>
<form method="post" class="card narrow" action="{{ $expense->exists ? route('expenses.update', $expense) : route('expenses.store') }}">
    @csrf @if($expense->exists) @method('PUT') @endif
    <x-field name="description" label="الوصف" :value="$expense->description" required />
    <x-field name="amount" label="المبلغ (د.ع)" type="number" step="any" min="0" :value="$expense->amount" required />
    <x-field name="spent_on" label="التاريخ" type="date" :value="$expense->spent_on?->toDateString()" required />
    <x-select name="category" label="الفئة" :options="\App\Models\Expense::CATEGORIES" :value="$expense->category" required />
    <x-select name="method" label="طريقة الدفع" :options="\App\Models\Payment::METHODS" :value="$expense->method" required />
    <x-field name="notes" label="ملاحظات" type="textarea" :value="$expense->notes" />
    <div class="form-actions"><button class="btn btn-primary">حفظ</button><a class="btn" href="{{ route('expenses.index') }}">إلغاء</a></div>
</form>
@endsection
