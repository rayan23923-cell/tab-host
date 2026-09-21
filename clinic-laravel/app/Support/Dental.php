<?php

namespace App\Support;

/** Dental reference data used by the chart and the oral examination (ported from the Flutter app). */
final class Dental
{
    /** FDI notation, permanent teeth, in the order they are drawn (patient's right on the viewer's left). */
    public const UPPER = [18, 17, 16, 15, 14, 13, 12, 11, 21, 22, 23, 24, 25, 26, 27, 28];
    public const LOWER = [48, 47, 46, 45, 44, 43, 42, 41, 31, 32, 33, 34, 35, 36, 37, 38];

    /** status key => [Arabic label, colour] */
    public const STATUSES = [
        'healthy' => ['سليم', '#ffffff'],
        'caries' => ['تسوس', '#ef4444'],
        'filled' => ['حشوة', '#3b82f6'],
        'root_canal' => ['علاج عصب', '#a855f7'],
        'crown' => ['تاج', '#f59e0b'],
        'bridge' => ['جسر', '#14b8a6'],
        'implant' => ['زرعة', '#0ea5e9'],
        'fracture' => ['كسر', '#f97316'],
        'extraction' => ['يحتاج خلع', '#be123c'],
        'missing' => ['مفقود', '#9ca3af'],
    ];

    /** oral examination item => Arabic label */
    public const EXAM_ITEMS = [
        'lips' => 'الشفتان',
        'tongue' => 'اللسان',
        'palate' => 'سقف الحلق',
        'gums' => 'اللثة',
        'floor_of_mouth' => 'قاع الفم',
        'cheeks' => 'باطن الخدين',
        'tmj' => 'المفصل الفكي الصدغي',
        'lymph_nodes' => 'العقد اللمفاوية',
        'saliva' => 'اللعاب',
    ];

    public const EXAM_STATES = ['healthy' => 'سليم', 'attention' => 'يحتاج انتباه', 'pathological' => 'مرضي'];

    public static function teeth(): array
    {
        return array_merge(self::UPPER, self::LOWER);
    }
}
