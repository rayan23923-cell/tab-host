<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="robots" content="noindex, nofollow">
    <title>@yield('title', 'لوحة التحكم') — {{ clinic('clinic_name') }}</title>
    <link rel="stylesheet" href="{{ asset('assets/app.css') }}">
</head>
<body>
@php
    $u = auth()->user();
    $nav = [
        ['dashboard', 'الرئيسية', 'home', null, 'dashboard'],
        ['clinics.index', 'العيادات', 'shield', 'clinics.manage', 'clinics.*'],
        ['patients.index', 'المرضى', 'users', 'patients.view', 'patients.*'],
        ['appointments.index', 'المواعيد', 'calendar', 'appointments.manage', 'appointments.*'],
        ['queue.index', 'قائمة الانتظار', 'queue', 'queue.manage', 'queue.*'],
        ['drugs.index', 'الأدوية', 'pill', 'drugs.manage', 'drugs.*'],
        ['services.index', 'الخدمات والأسعار', 'tag', 'services.manage', 'services.*'],
        ['expenses.index', 'المصروفات', 'wallet', 'expenses.manage', 'expenses.*'],
        ['reports.index', 'التقارير', 'chart', 'reports.view', 'reports.*'],
        ['users.index', 'المستخدمون', 'shield', 'users.manage', 'users.*'],
        ['activity.index', 'سجل النشاط', 'list', 'logs.view', 'activity.*'],
        ['settings.edit', 'الإعدادات', 'settings', 'settings.manage', 'settings.*'],
    ];
@endphp
<input type="checkbox" id="nav-toggle" class="nav-toggle" hidden>
<div class="shell">
    <aside class="sidebar" id="sidebar">
        <a class="brand" href="{{ route('dashboard') }}">
            <span class="brand-mark"><x-icon name="tooth" /></span>
            <span class="brand-name">{{ clinic('clinic_name') }}</span>
        </a>
        <nav>
            @foreach($nav as [$route, $label, $icon, $perm, $pattern])
                @if(! $perm || $u->can($perm))
                    <a href="{{ route($route) }}" @class(['nav-link', 'active' => request()->routeIs($pattern)])><x-icon :name="$icon" />{{ $label }}</a>
                @endif
            @endforeach
        </nav>
        <div class="side-foot">
            <a href="{{ route('account.password') }}" class="nav-link"><x-icon name="settings" />تغيير كلمة المرور</a>
            <form method="post" action="{{ route('logout') }}">@csrf
                <button class="nav-link linklike"><x-icon name="logout" />تسجيل الخروج</button>
            </form>
        </div>
    </aside>
    <label for="nav-toggle" class="scrim"></label>
    <div class="main">
        <header class="topbar">
            <label for="nav-toggle" class="menu-btn" aria-label="القائمة"><x-icon name="menu" /></label>
            <form class="quick-search" method="get" action="{{ route('patients.index') }}" role="search">
                @can('patients.view')
                    <x-icon name="search" />
                    <input type="search" name="q" placeholder="بحث عن مريض بالاسم أو الهاتف أو رقم الملف" aria-label="بحث عن مريض">
                @endcan
            </form>
            <div class="who"><span class="avatar">{{ mb_substr($u->name, 0, 1) }}</span><span class="who-text"><strong>{{ $u->name }}</strong><small>{{ $u->roleLabel() }}</small></span></div>
        </header>
        <main class="content">
            <x-flash />
            @yield('content')
        </main>
        <footer class="foot">{{ clinic('clinic_name') }} — نظام إدارة العيادة</footer>
    </div>
</div>
<script src="{{ asset('assets/app.js') }}" defer></script>
</body>
</html>
