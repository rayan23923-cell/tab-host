<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
    <meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
    <title>@yield('code') — نظام العيادة</title>
    <link rel="stylesheet" href="{{ asset('assets/app.css') }}">
</head>
<body class="guest">
    <div class="error-page"><h1>@yield('code')</h1><p>@yield('message')</p><a class="btn btn-primary" href="{{ url('/') }}">العودة إلى الرئيسية</a></div>
</body>
</html>
