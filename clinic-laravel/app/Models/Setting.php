<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class Setting extends Model
{
    public $timestamps = false;
    public $incrementing = false;
    protected $primaryKey = 'name';
    protected $keyType = 'string';
    protected $guarded = [];

    public const DEFAULTS = [
        'clinic_name' => 'عيادتي',
        'clinic_phone' => '',
        'clinic_address' => '',
        'prescription_footer' => 'نتمنى لكم الشفاء العاجل',
        'default_appointment_minutes' => '30',
        'usd_rate' => '1500',
    ];

    private static ?array $cache = null;

    public static function get(string $name, ?string $default = null): ?string
    {
        self::$cache ??= static::query()->pluck('value', 'name')->all();

        return self::$cache[$name] ?? self::DEFAULTS[$name] ?? $default;
    }

    public static function put(string $name, ?string $value): void
    {
        static::updateOrCreate(['name' => $name], ['value' => $value]);
        self::$cache = null;
    }

    public static function flush(): void
    {
        self::$cache = null;
    }
}
