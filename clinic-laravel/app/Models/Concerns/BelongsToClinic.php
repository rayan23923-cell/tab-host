<?php

namespace App\Models\Concerns;

use App\Models\Clinic;
use App\Support\ClinicContext;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/**
 * Makes a model private to one clinic: reads see only the current clinic's rows (and none at all when there is no
 * clinic, so a mistake fails closed), and new rows are stamped with the current clinic.
 */
trait BelongsToClinic
{
    public static function bootBelongsToClinic(): void
    {
        static::addGlobalScope('clinic', function (Builder $query) {
            $id = ClinicContext::id();
            $table = $query->getModel()->getTable();
            $id ? $query->where($table.'.clinic_id', $id) : $query->whereRaw('1 = 0');
        });

        static::creating(function (Model $model) {
            $model->clinic_id ??= ClinicContext::require();
        });
    }

    public function clinic(): BelongsTo
    {
        return $this->belongsTo(Clinic::class);
    }
}
