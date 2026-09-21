@extends('layouts.app')
@section('title', 'الرئيسية')
@section('content')
<div class="page-head">
    <div><h1>أهلاً، {{ auth()->user()->name }}</h1><p class="muted">{{ now()->translatedFormat('l j F Y') }}</p></div>
    <div class="actions">
        @can('patients.create')<a class="btn btn-primary" href="{{ route('patients.create') }}"><x-icon name="plus" />مريض جديد</a>@endcan
        @can('appointments.manage')<a class="btn" href="{{ route('appointments.create') }}"><x-icon name="calendar" />موعد جديد</a>@endcan
    </div>
</div>

<div class="stats">
    <div class="stat"><span class="stat-n">{{ $stats['patients'] }}</span><span class="stat-l">مريض مسجّل</span></div>
    <div class="stat"><span class="stat-n">{{ $stats['appointments_today'] }}</span><span class="stat-l">مواعيد اليوم</span></div>
    <div class="stat"><span class="stat-n">{{ $stats['waiting'] }}</span><span class="stat-l">في الانتظار</span></div>
    <div class="stat"><span class="stat-n">{{ $stats['new_patients_month'] }}</span><span class="stat-l">مرضى جدد هذا الشهر</span></div>
    @isset($stats['income_month'])<div class="stat stat-money"><span class="stat-n">{{ money($stats['income_month']) }}</span><span class="stat-l">إيراد هذا الشهر</span></div>@endisset
</div>

<div class="grid-2">
    <section class="card">
        <div class="card-head"><h2>مواعيد اليوم</h2>@can('appointments.manage')<a href="{{ route('appointments.index') }}">عرض الكل</a>@endcan</div>
        @forelse($appointments as $a)
            <div class="row-item">
                <span class="time">{{ $a->starts_at->format('H:i') }}</span>
                <div class="grow"><a href="{{ route('patients.show', $a->patient) }}"><strong>{{ $a->patient->name }}</strong></a>
                    <small class="muted">{{ $a->doctor?->name ?? 'بدون طبيب' }}@if($a->reason) — {{ $a->reason }}@endif</small></div>
                <span class="badge s-{{ $a->status }}">{{ $a->statusLabel() }}</span>
            </div>
        @empty
            <p class="empty">لا توجد مواعيد اليوم.</p>
        @endforelse
    </section>

    <section class="card">
        <div class="card-head"><h2>متابعات قريبة</h2></div>
        @forelse($followUps as $f)
            <div class="row-item">
                <span class="time {{ $f->scheduled_on->isPast() && ! $f->scheduled_on->isToday() ? 'late' : '' }}">{{ $f->scheduled_on->format('m/d') }}</span>
                <div class="grow"><a href="{{ route('patients.show', $f->patient) }}"><strong>{{ $f->patient->name }}</strong></a><small class="muted">{{ $f->title }}</small></div>
            </div>
        @empty
            <p class="empty">لا توجد متابعات مستحقة.</p>
        @endforelse
    </section>
</div>

@can('patients.view')
<section class="card">
    <div class="card-head"><h2>آخر المرضى المسجّلين</h2><a href="{{ route('patients.index') }}">كل المرضى</a></div>
    <div class="chips">
        @forelse($recentPatients as $p)<a class="chip" href="{{ route('patients.show', $p) }}">{{ $p->name }} <small>{{ $p->file_no }}</small></a>@empty<p class="empty">لا يوجد مرضى بعد.</p>@endforelse
    </div>
</section>
@endcan
@endsection
