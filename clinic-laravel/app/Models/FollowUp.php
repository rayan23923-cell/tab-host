<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class FollowUp extends Model
{
    protected $guarded = [];

    protected function casts(): array
    {
        return ['scheduled_on' => 'date', 'is_completed' => 'boolean'];
    }

    public function patient(): BelongsTo { return $this->belongsTo(Patient::class); }
}
