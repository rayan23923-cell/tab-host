<?php

namespace App\Models;

use App\Models\Concerns\BelongsToClinic;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class QueueEntry extends Model
{
    use BelongsToClinic;

    public const STATUSES = ['waiting' => 'ينتظر', 'in_progress' => 'عند الطبيب', 'done' => 'انتهى', 'cancelled' => 'ملغي'];

    protected $guarded = [];

    protected function casts(): array
    {
        return ['queue_date' => 'date'];
    }

    public function patient(): BelongsTo { return $this->belongsTo(Patient::class); }
}
