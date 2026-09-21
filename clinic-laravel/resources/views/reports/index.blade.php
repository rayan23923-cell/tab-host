@extends('layouts.app')
@section('title', 'التقارير')
@section('content')
<div class="page-head"><h1>التقارير المالية</h1></div>
<form class="toolbar" method="get"><input type="month" name="month" value="{{ $month->format('Y-m') }}" aria-label="الشهر"><button class="btn">عرض</button><button type="button" class="btn" data-print>طباعة</button></form>
<div class="stats">
    <div class="stat stat-money"><span class="stat-n">{{ money($income) }}</span><span class="stat-l">الإيراد</span></div>
    <div class="stat"><span class="stat-n">{{ money($spent) }}</span><span class="stat-l">المصروفات</span></div>
    <div class="stat {{ $net < 0 ? 'stat-bad' : 'stat-money' }}"><span class="stat-n">{{ money($net) }}</span><span class="stat-l">الصافي</span></div>
    <div class="stat"><span class="stat-n">{{ $newPatients }}</span><span class="stat-l">مرضى جدد</span></div>
</div>
<div class="grid-2">
    <section class="card"><h2>الإيراد حسب الطريقة</h2>
        @forelse($byMethod as $m => $t)<div class="row-item"><div class="grow">{{ \App\Models\Payment::METHODS[$m] ?? $m }}</div><strong>{{ money($t) }}</strong></div>@empty<p class="empty">لا توجد دفعات.</p>@endforelse</section>
    <section class="card"><h2>المصروفات حسب الفئة</h2>
        @forelse($byCategory as $c => $t)<div class="row-item"><div class="grow">{{ \App\Models\Expense::CATEGORIES[$c] ?? $c }}</div><strong>{{ money($t) }}</strong></div>@empty<p class="empty">لا توجد مصروفات.</p>@endforelse</section>
</div>
<section class="card"><h2>حصص الأطباء (بنود منفّذة)</h2>
    <table class="table"><thead><tr><th>الطبيب</th><th>عدد البنود</th><th>قيمتها</th><th>حصة الطبيب</th></tr></thead><tbody>
        @forelse($doctorShares as $name => $row)<tr><td>{{ $name }}</td><td>{{ $row['count'] }}</td><td>{{ money($row['revenue']) }}</td><td><strong>{{ money($row['share']) }}</strong></td></tr>@empty<tr><td colspan="4" class="empty">لا توجد بنود منفّذة هذا الشهر.</td></tr>@endforelse
    </tbody></table></section>
<div class="grid-2">
    <section class="card"><h2>المواعيد حسب الحالة</h2>
        @forelse($appointmentStatuses as $s => $t)<div class="row-item"><div class="grow">{{ \App\Models\Appointment::STATUSES[$s] ?? $s }}</div><strong>{{ $t }}</strong></div>@empty<p class="empty">لا توجد مواعيد.</p>@endforelse</section>
    <section class="card"><h2>أعلى المتبقيات على المرضى</h2>
        @forelse($debtors as $row)<div class="row-item"><a class="grow" href="{{ route('patients.show', $row['patient']) }}">{{ $row['patient']->name }}</a><strong class="late">{{ money($row['balance']) }}</strong></div>@empty<p class="empty">لا توجد متبقيات.</p>@endforelse</section>
</div>
@endsection
