@extends('layouts.app')
@section('title', 'قائمة الانتظار')
@section('content')
<div class="page-head"><h1>قائمة الانتظار — {{ today()->translatedFormat('j F') }}</h1></div>
<form class="card inline-form" method="post" action="{{ route('queue.store') }}">
    @csrf
    <x-select name="patient_id" label="المريض" :options="$patients->mapWithKeys(fn ($p) => [$p->id => $p->name.' — '.$p->file_no])->all()" required placeholder="— اختر المريض —" />
    <x-field name="service_type" label="نوع الخدمة" />
    <button class="btn btn-primary">إضافة للانتظار</button>
</form>
<div class="queue">
    @forelse($entries as $e)
        <div class="ticket t-{{ $e->status }}">
            <span class="ticket-n">{{ $e->number }}</span>
            <div class="grow"><a href="{{ route('patients.show', $e->patient) }}"><strong>{{ $e->patient->name }}</strong></a><small class="muted">{{ $e->service_type ?: '—' }}</small></div>
            <span class="badge">{{ \App\Models\QueueEntry::STATUSES[$e->status] }}</span>
            <form method="post" action="{{ route('queue.update', $e) }}" class="inline">@csrf @method('PATCH')
                @if($e->status === 'waiting')<button class="btn btn-sm btn-primary" name="status" value="in_progress">استدعاء</button>@endif
                @if($e->status === 'in_progress')<button class="btn btn-sm btn-primary" name="status" value="done">إنهاء</button>@endif
                @if(in_array($e->status, ['waiting', 'in_progress']))<button class="btn btn-sm btn-danger-o" name="status" value="cancelled">إلغاء</button>@endif
            </form>
        </div>
    @empty <p class="empty">لا يوجد أحد في الانتظار اليوم.</p> @endforelse
</div>
@endsection
