@extends('layouts.app')
@section('title', $patient->name)
@section('content')
@php
    use App\Support\Dental;
    $canClinical = auth()->user()->can('patients.clinical');
    $chart = $patient->dental_chart ?? [];
    $exam = $patient->oral_examination ?? [];
    $selected = $patient->conditions->pluck('id')->all();
@endphp
<div class="page-head patient-head">
    <div class="ph-main">
        <span class="avatar big">{{ mb_substr($patient->name, 0, 1) }}</span>
        <div>
            <h1>{{ $patient->name }} @if($patient->is_archived)<span class="badge s-cancelled">مؤرشف</span>@endif</h1>
            <p class="muted"><code>{{ $patient->file_no }}</code> · {{ $patient->sex === 'male' ? 'ذكر' : 'أنثى' }}@if($patient->age) · {{ $patient->age }} سنة@endif @if($patient->phone) · <span dir="ltr">{{ $patient->phone }}</span>@endif</p>
            @if($patient->is_pregnant)<span class="badge s-arrived">حامل</span>@endif
        </div>
    </div>
    <div class="actions">
        @can('appointments.manage')<a class="btn" href="{{ route('appointments.create', ['patient_id' => $patient->id]) }}"><x-icon name="calendar" />موعد</a>@endcan
        @can('prescriptions.manage')<a class="btn" href="{{ route('prescriptions.create', $patient) }}"><x-icon name="pill" />وصفة</a>@endcan
        @can('patients.edit')<a class="btn" href="{{ route('patients.edit', $patient) }}">تعديل</a>@endcan
        @can('patients.archive')
            <form method="post" action="{{ route($patient->is_archived ? 'patients.restore' : 'patients.archive', $patient) }}" data-confirm="{{ $patient->is_archived ? 'استرجاع هذا المريض؟' : 'أرشفة هذا المريض؟ لن يظهر في القوائم لكن بياناته تبقى محفوظة.' }}">@csrf
                <button class="btn btn-danger-o">{{ $patient->is_archived ? 'استرجاع' : 'أرشفة' }}</button></form>
        @endcan
    </div>
</div>

@if($patient->allergies || $patient->drug_sensitivity)
    <div class="flash flash-bad"><strong>تنبيه حساسية:</strong> {{ collect([$patient->allergies, $patient->drug_sensitivity])->filter()->join(' — ') }}</div>
@endif

<nav class="tabs" aria-label="أقسام الملف">
    <a href="#overview">نظرة عامة</a><a href="#clinical">السجل السريري</a>@if($canSeeMoney)<a href="#billing">الخطط والحسابات</a>@endif
    @can('prescriptions.manage')<a href="#prescriptions">الوصفات</a>@endcan<a href="#appointments">المواعيد</a><a href="#followups">المتابعات</a>@can('files.manage')<a href="#files">الملفات</a>@endcan
</nav>

<section id="overview" class="card">
    <h2>نظرة عامة</h2>
    <dl class="facts">
        <div><dt>العنوان</dt><dd>{{ $patient->address ?: '—' }}</dd></div>
        <div><dt>البريد</dt><dd dir="ltr">{{ $patient->email ?: '—' }}</dd></div>
        <div><dt>المهنة</dt><dd>{{ $patient->occupation ?: '—' }}</dd></div>
        <div><dt>الطبيب المعالج</dt><dd>{{ $patient->assignedDoctor?->name ?? '—' }}</dd></div>
        <div><dt>الطبيب المحوِّل</dt><dd>{{ $patient->referral_doctor ?: '—' }}</dd></div>
        <div><dt>تاريخ التسجيل</dt><dd>{{ $patient->created_at->format('Y/m/d') }}</dd></div>
        @if($canSeeMoney)<div><dt>المتبقي على المريض</dt><dd><strong class="{{ $patient->balance() > 0 ? 'late' : '' }}">{{ money($patient->balance()) }}</strong></dd></div>@endif
    </dl>
    @if($patient->medical_history)<h3>التاريخ المرضي</h3><p class="prose">{{ $patient->medical_history }}</p>@endif
    @if($patient->current_medications)<h3>الأدوية الحالية</h3><p class="prose">{{ $patient->current_medications }}</p>@endif
</section>

<section id="clinical" class="card">
    <h2>السجل السريري</h2>
    <form method="post" action="{{ route('patients.clinical', $patient) }}">
        @csrf @method('PUT')
        <h3>مخطط الأسنان</h3>
        <p class="muted small">اختر الحالة من الألوان ثم اضغط على السن لتطبيقها. اضغط مرة ثانية لإرجاعه سليماً.</p>
        <div class="dental" data-chart data-readonly="{{ $canClinical ? 0 : 1 }}">
            @foreach([Dental::UPPER, Dental::LOWER] as $arch)
                <div class="arch" dir="ltr">
                    @foreach($arch as $t)
                        <button type="button" class="tooth" data-tooth="{{ $t }}" data-status="{{ $chart[$t] ?? 'healthy' }}" title="السن {{ $t }}"><span>{{ $t }}</span></button>
                    @endforeach
                </div>
            @endforeach
            @if($canClinical)
                <div class="legend">
                    @foreach(Dental::STATUSES as $key => [$label, $color])
                        <button type="button" class="legend-item {{ $key === 'caries' ? 'on' : '' }}" data-brush="{{ $key }}" style="--c: {{ $color }}"><i></i>{{ $label }}</button>
                    @endforeach
                </div>
            @endif
            <div data-chart-inputs hidden>
                @foreach($chart as $tooth => $status)<input type="hidden" name="dental_chart[{{ $tooth }}]" value="{{ $status }}">@endforeach
            </div>
        </div>

        <h3>فحص الفم</h3>
        <div class="exam">
            @foreach(Dental::EXAM_ITEMS as $key => $label)
                <div class="exam-row"><span>{{ $label }}</span>
                    <select name="oral_examination[{{ $key }}]" @disabled(! $canClinical)>
                        @foreach(Dental::EXAM_STATES as $sk => $sl)<option value="{{ $sk }}" @selected(($exam[$key] ?? 'healthy') === $sk)>{{ $sl }}</option>@endforeach
                    </select></div>
            @endforeach
        </div>

        <h3>الحالات المرضية</h3>
        <div class="conds">
            @foreach($allConditions->groupBy('type') as $type => $list)
                <fieldset><legend>{{ $type === 'oral' ? 'أمراض الفم والأسنان' : 'أمراض عامة' }}</legend>
                    @foreach($list as $c)<label class="check"><input type="checkbox" name="conditions[]" value="{{ $c->id }}" @checked(in_array($c->id, $selected)) @disabled(! $canClinical)> {{ $c->name }}</label>@endforeach
                </fieldset>
            @endforeach
        </div>
        @if($canClinical)<div class="form-grid"><x-field name="new_condition" label="إضافة حالة أخرى" /></div>@endif

        <div class="form-grid">
            <x-field name="chief_complaint" label="الشكوى الرئيسية" type="textarea" :value="$patient->chief_complaint" class="span-2" :disabled="! $canClinical" />
            <x-field name="diagnosis" label="التشخيص" type="textarea" :value="$patient->diagnosis" :disabled="! $canClinical" />
            <x-field name="additional_exam_notes" label="ملاحظات الفحص" type="textarea" :value="$patient->additional_exam_notes" :disabled="! $canClinical" />
        </div>
        @if($canClinical)<div class="form-actions"><button class="btn btn-primary">حفظ السجل السريري</button></div>@endif
    </form>
</section>

@if($canSeeMoney)
<section id="billing" class="card">
    <h2>خطط العلاج والحسابات</h2>
    <div class="money-row">
        <div><small>إجمالي الخطط</small><strong>{{ money($patient->totalCharges()) }}</strong></div>
        <div><small>المدفوع</small><strong>{{ money($patient->totalPaid()) }}</strong></div>
        <div><small>المتبقي</small><strong class="{{ $patient->balance() > 0 ? 'late' : 'ok' }}">{{ money($patient->balance()) }}</strong></div>
    </div>

    <h3>الخطط</h3>
    @forelse($patient->plans as $plan)
        <div class="row-item">
            <div class="grow"><a href="{{ route('plans.show', $plan) }}"><strong>{{ $plan->title }}</strong></a>
                <small class="muted">{{ $plan->planned_on->format('Y/m/d') }} — {{ $plan->items->count() }} بند — {{ money($plan->items->sum('cost')) }}</small></div>
            <span class="badge p-{{ $plan->status }}">{{ \App\Models\TreatmentPlan::STATUSES[$plan->status] }}</span>
        </div>
    @empty <p class="empty">لا توجد خطط علاج.</p> @endforelse

    @can('plans.manage')
    <details class="fold"><summary>+ خطة علاج جديدة</summary>
        <form method="post" action="{{ route('plans.store', $patient) }}" data-plan-form>
            @csrf
            <div class="form-grid">
                <x-field name="title" label="عنوان الخطة" required class="span-2" id="plan_title" />
                <x-field name="planned_on" label="التاريخ" type="date" :value="today()->toDateString()" required id="plan_date" />
                <x-select name="doctor_id" label="الطبيب" :options="$doctors->pluck('name', 'id')->all()" :value="$patient->assigned_doctor_id" placeholder="— غير محدد —" id="plan_doctor" />
            </div>
            <div data-rows="plan-item-tpl" class="rows"></div>
            <button type="button" class="btn btn-sm" data-add-row="plan-item-tpl">+ إضافة بند</button>
            <div class="total-line">إجمالي الخطة: <strong data-plan-total>0</strong> د.ع</div>
            <x-field name="notes" label="ملاحظات" type="textarea" id="plan_notes" />
            <button class="btn btn-primary">حفظ الخطة</button>
        </form>
        <template id="plan-item-tpl">
            <div class="row-grid plan-row">
                <select name="items[__i__][service_id]" data-service-pick aria-label="الخدمة">
                    <option value="">— خدمة من القائمة —</option>
                    @foreach($services as $s)<option value="{{ $s->id }}" data-name="{{ $s->name }}" data-cost="{{ $s->cost }}" data-expense="{{ $s->expense }}" data-pct="{{ $s->doctor_percentage }}">{{ $s->name }}</option>@endforeach
                </select>
                <input name="items[__i__][name]" placeholder="اسم البند" required aria-label="اسم البند">
                <input name="items[__i__][tooth_id]" placeholder="السن" size="4" aria-label="السن">
                <input name="items[__i__][cost]" type="number" min="0" step="any" placeholder="السعر" data-cost required aria-label="السعر">
                <input name="items[__i__][expense]" type="number" min="0" step="any" placeholder="التكلفة" aria-label="التكلفة">
                <input name="items[__i__][doctor_percentage]" type="number" min="0" max="100" step="any" placeholder="% الطبيب" aria-label="نسبة الطبيب">
                <button type="button" class="btn btn-sm btn-danger-o" data-remove-row aria-label="حذف البند">×</button>
            </div>
        </template>
    </details>
    @endcan

    <h3>الدفعات</h3>
    <table class="table">
        <thead><tr><th>التاريخ</th><th>المبلغ</th><th>الطريقة</th><th>الاستلام</th><th></th></tr></thead>
        <tbody>
        @forelse($patient->payments as $pay)
            <tr>
                <td>{{ $pay->paid_on->format('Y/m/d') }}</td>
                <td><strong>{{ money($pay->amount) }}</strong>@if($pay->currency === 'USD')<small class="muted"> ({{ number_format($pay->original_amount, 2) }}$ × {{ (float) $pay->exchange_rate }})</small>@endif</td>
                <td>{{ \App\Models\Payment::METHODS[$pay->method] }}</td>
                <td>{{ $pay->receiver?->name ?? '—' }}</td>
                <td class="right">
                    <a class="btn btn-sm" href="{{ route('payments.receipt', $pay) }}" target="_blank">إيصال</a>
                    @can('payments.manage')<form class="inline" method="post" action="{{ route('payments.destroy', $pay) }}" data-confirm="حذف هذه الدفعة؟">@csrf @method('DELETE')<button class="btn btn-sm btn-danger-o">حذف</button></form>@endcan
                </td>
            </tr>
        @empty <tr><td colspan="5" class="empty">لا توجد دفعات.</td></tr> @endforelse
        </tbody>
    </table>
    @can('payments.manage')
    <details class="fold"><summary>+ تسجيل دفعة</summary>
        <form method="post" action="{{ route('payments.store', $patient) }}" data-payment-form>
            @csrf
            <div class="form-grid">
                <x-field name="amount" label="المبلغ" type="number" step="any" min="0" required id="pay_amount" />
                <x-select name="currency" label="العملة" :options="['IQD' => 'دينار عراقي', 'USD' => 'دولار']" :value="'IQD'" required id="pay_currency" />
                <x-field name="exchange_rate" label="سعر الدولار (دينار)" type="number" step="any" :value="clinic('usd_rate')" id="pay_rate" hint="يُستخدم عند الدفع بالدولار فقط." />
                <x-select name="method" label="الطريقة" :options="\App\Models\Payment::METHODS" :value="'cash'" required id="pay_method" />
                <x-field name="paid_on" label="التاريخ" type="date" :value="today()->toDateString()" required id="pay_date" />
                <x-select name="treatment_plan_id" label="على خطة" :options="$patient->plans->pluck('title', 'id')->all()" placeholder="— دفعة عامة —" id="pay_plan" />
                <x-field name="notes" label="ملاحظات" class="span-2" id="pay_notes" />
            </div>
            <button class="btn btn-primary">تسجيل الدفعة</button>
        </form>
    </details>
    @endcan
</section>
@endif

@can('prescriptions.manage')
<section id="prescriptions" class="card">
    <div class="card-head"><h2>الوصفات الطبية</h2><a class="btn btn-sm" href="{{ route('prescriptions.create', $patient) }}">+ وصفة جديدة</a></div>
    @forelse($patient->prescriptions as $rx)
        <div class="row-item">
            <div class="grow"><a href="{{ route('prescriptions.show', $rx) }}"><strong>وصفة {{ $rx->prescribed_on->format('Y/m/d') }}</strong></a>
                <small class="muted">{{ $rx->items->pluck('drug_name')->join('، ') }}</small></div>
            <small class="muted">{{ $rx->doctor?->name }}</small>
        </div>
    @empty <p class="empty">لا توجد وصفات.</p> @endforelse
</section>
@endcan

<section id="appointments" class="card">
    <h2>المواعيد</h2>
    @forelse($patient->appointments as $a)
        <div class="row-item">
            <span class="time wide">{{ $a->starts_at->format('Y/m/d H:i') }}</span>
            <div class="grow">{{ $a->doctor?->name ?? 'بدون طبيب' }}@if($a->reason) — {{ $a->reason }}@endif</div>
            <span class="badge s-{{ $a->status }}">{{ $a->statusLabel() }}</span>
        </div>
    @empty <p class="empty">لا توجد مواعيد.</p> @endforelse
</section>

<section id="followups" class="card">
    <h2>المتابعات</h2>
    @forelse($patient->followUps as $f)
        <div class="row-item {{ $f->is_completed ? 'done' : '' }}">
            @can('followups.manage')
            <form method="post" action="{{ route('followups.toggle', $f) }}">@csrf @method('PATCH')<button class="check-btn" aria-label="تبديل الإنجاز">{{ $f->is_completed ? '☑' : '☐' }}</button></form>
            @endcan
            <span class="time">{{ $f->scheduled_on->format('m/d') }}</span>
            <div class="grow"><strong>{{ $f->title }}</strong>@if($f->description)<small class="muted">{{ $f->description }}</small>@endif</div>
            @can('followups.manage')<form method="post" action="{{ route('followups.destroy', $f) }}" data-confirm="حذف المتابعة؟">@csrf @method('DELETE')<button class="btn btn-sm btn-danger-o">حذف</button></form>@endcan
        </div>
    @empty <p class="empty">لا توجد متابعات.</p> @endforelse
    @can('followups.manage')
    <details class="fold"><summary>+ متابعة جديدة</summary>
        <form method="post" action="{{ route('followups.store', $patient) }}">
            @csrf
            <div class="form-grid">
                <x-field name="title" label="العنوان" required id="fu_title" />
                <x-field name="scheduled_on" label="التاريخ" type="date" :value="today()->addWeek()->toDateString()" required id="fu_date" />
                <x-field name="description" label="التفاصيل" type="textarea" class="span-2" id="fu_desc" />
            </div>
            <button class="btn btn-primary">إضافة</button>
        </form>
    </details>
    @endcan
</section>

@can('files.manage')
<section id="files" class="card">
    <h2>الصور والأشعة والملفات</h2>
    <form method="post" action="{{ route('files.store', $patient) }}" enctype="multipart/form-data" class="upload">
        @csrf
        <x-select name="kind" label="النوع" :options="\App\Models\PatientFile::KINDS" :value="'photo'" required id="file_kind" />
        <div class="field"><label for="file_input">الملف <span class="req">*</span></label><input id="file_input" type="file" name="file" required>@error('file')<small class="error">{{ $message }}</small>@enderror</div>
        <x-field name="notes" label="ملاحظة" id="file_notes" />
        <button class="btn btn-primary">رفع</button>
    </form>
    <p class="muted small">الصور: JPG/PNG/WEBP — الأشعة: صور أو PDF — النماذج ثلاثية الأبعاد: STL — المستندات: PDF/Word. الحد الأقصى 60 ميغابايت.</p>
    <div class="gallery">
        @forelse($patient->files as $f)
            <figure class="file">
                @if($f->isImage())<a href="{{ route('files.show', $f) }}" target="_blank"><img src="{{ route('files.show', $f) }}" alt="{{ $f->original_name }}" loading="lazy"></a>
                @else<a class="file-icon" href="{{ route('files.show', $f) }}" target="_blank">{{ strtoupper(pathinfo($f->original_name, PATHINFO_EXTENSION)) }}</a>@endif
                <figcaption><span class="badge">{{ \App\Models\PatientFile::KINDS[$f->kind] }}</span> {{ $f->original_name }}<br><small class="muted">{{ number_format($f->size / 1048576, 1) }} م.ب — {{ $f->created_at->format('Y/m/d') }}</small>
                    <form method="post" action="{{ route('files.destroy', $f) }}" data-confirm="حذف هذا الملف نهائياً؟">@csrf @method('DELETE')<button class="link-danger">حذف</button></form></figcaption>
            </figure>
        @empty <p class="empty">لا توجد ملفات.</p> @endforelse
    </div>
</section>
@endcan
@endsection
