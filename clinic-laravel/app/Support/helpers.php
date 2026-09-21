<?php

use App\Models\Setting;

if (! function_exists('money')) {
    /** 1250000 => "1,250,000 د.ع" (the clinic works in Iraqi dinar). */
    function money(float|int|string|null $amount): string
    {
        return number_format((float) $amount, 0, '.', ',').' د.ع';
    }
}

if (! function_exists('clinic')) {
    /** A setting of the current clinic. Outside any clinic (login page, super admin) the name is the platform's. */
    function clinic(string $key, ?string $default = null): ?string
    {
        if ($key === 'clinic_name' && \App\Support\ClinicContext::id() === null) {
            return 'نظام إدارة العيادات';
        }

        return Setting::get($key, $default);
    }
}

if (! function_exists('arabic_date')) {
    function arabic_date($date, string $format = 'Y/m/d'): string
    {
        return $date ? \Illuminate\Support\Carbon::parse($date)->format($format) : '—';
    }
}
