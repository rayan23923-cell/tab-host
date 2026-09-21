<?php

namespace App\Models;

use App\Models\Concerns\BelongsToClinic;
use Illuminate\Database\Eloquent\Model;

class Expense extends Model
{
    use BelongsToClinic;

    public const CATEGORIES = [
        'salaries' => 'رواتب', 'rent' => 'إيجار', 'utilities' => 'كهرباء وماء وإنترنت', 'materials' => 'مواد ومستلزمات',
        'equipment' => 'أجهزة ومعدات', 'lab' => 'مختبر أسنان', 'maintenance' => 'صيانة', 'other' => 'أخرى',
    ];

    protected $guarded = [];

    protected function casts(): array
    {
        return ['spent_on' => 'date', 'amount' => 'float'];
    }
}
