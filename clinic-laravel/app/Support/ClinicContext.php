<?php

namespace App\Support;

use Closure;
use Illuminate\Support\Facades\Auth;
use Illuminate\Validation\Rules\Exists;
use Illuminate\Validation\Rule;

/**
 * Which clinic the current work belongs to. Every clinic-owned model is filtered by it and stamped with it.
 *
 * Order of precedence: an explicit run() block, then the logged-in user's clinic, then (guests, console, tests)
 * a fallback. A logged-in user without a clinic, i.e. the super admin, deliberately gets NO clinic: they manage
 * clinics but can never read a patient record.
 */
final class ClinicContext
{
    private static ?int $forced = null;
    private static ?int $fallback = null;

    public static function id(): ?int
    {
        if (self::$forced !== null) {
            return self::$forced;
        }
        $user = Auth::user();
        if ($user) {
            return $user->clinic_id ? (int) $user->clinic_id : null;
        }

        return self::$fallback;
    }

    public static function require(): int
    {
        return self::id() ?? throw new \LogicException('No clinic is selected for this operation.');
    }

    /** Runs $callback as if the given clinic were the current one. */
    public static function run(int $clinicId, Closure $callback): mixed
    {
        $previous = self::$forced;
        self::$forced = $clinicId;
        try {
            return $callback();
        } finally {
            self::$forced = $previous;
        }
    }

    /** For guests, console commands and tests: the clinic to use when nobody is logged in. */
    public static function setFallback(?int $clinicId): void
    {
        self::$fallback = $clinicId;
    }

    public static function reset(): void
    {
        self::$forced = null;
        self::$fallback = null;
    }

    /** A validation "exists" rule that only accepts rows of the current clinic. */
    public static function exists(string $table, string $column = 'id'): Exists
    {
        return Rule::exists($table, $column)->where('clinic_id', self::id() ?? 0);
    }
}
