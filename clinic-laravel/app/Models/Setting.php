<?php

namespace App\Models;

use App\Support\ClinicContext;
use Illuminate\Database\Eloquent\Model;

/** One clinic's settings. Without a clinic (guests, the super admin) only the defaults are visible. */
class Setting extends Model
{
    protected $table = 'clinic_settings';
    public $timestamps = false;
    protected $guarded = [];

    public const DEFAULTS = [
        'clinic_name' => 'عيادتي',
        'clinic_phone' => '',
        'clinic_address' => '',
        'prescription_footer' => 'نتمنى لكم الشفاء العاجل',
        'default_appointment_minutes' => '30',
        'usd_rate' => '1500',
    ];

    /** @var array<int, array<string, string|null>> */
    private static array $cache = [];

    public static function get(string $name, ?string $default = null): ?string
    {
        $id = ClinicContext::id();
        if ($id === null) {
            return self::DEFAULTS[$name] ?? $default;
        }
        self::$cache[$id] ??= static::query()->where('clinic_id', $id)->pluck('value', 'name')->all();

        return self::$cache[$id][$name] ?? self::DEFAULTS[$name] ?? $default;
    }

    public static function put(string $name, ?string $value): void
    {
        $id = ClinicContext::require();
        static::updateOrCreate(['clinic_id' => $id, 'name' => $name], ['value' => $value]);
        unset(self::$cache[$id]);
    }

    public static function flush(): void
    {
        self::$cache = [];
    }
}
