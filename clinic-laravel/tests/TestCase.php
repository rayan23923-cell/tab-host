<?php

namespace Tests;

use App\Models\Clinic;
use App\Models\Patient;
use App\Models\Setting;
use App\Models\User;
use App\Support\ClinicContext;
use Illuminate\Foundation\Testing\TestCase as BaseTestCase;

abstract class TestCase extends BaseTestCase
{
    protected function setUp(): void
    {
        parent::setUp();
        Setting::flush();
        ClinicContext::reset();
        // The migration creates the default clinic; guests and fixtures built before logging in belong to it.
        ClinicContext::setFallback(Clinic::query()->value('id'));
    }

    protected function tearDown(): void
    {
        ClinicContext::reset();
        parent::tearDown();
    }

    protected function clinic(): Clinic
    {
        return Clinic::query()->firstOrFail();
    }

    protected function otherClinic(string $name = 'عيادة ثانية'): Clinic
    {
        return Clinic::create(['name' => $name]);
    }

    protected function makeUser(string $role = 'admin', array $attributes = []): User
    {
        static $n = 0;
        $n++;

        return User::create($attributes + [
            'name' => "مستخدم $n",
            'email' => "user$n@clinic.test",
            'password' => 'Correct-Horse-9',
            'role' => $role,
            'clinic_id' => $role === 'super_admin' ? null : $this->clinic()->id,
            'is_active' => true,
            'must_change_password' => false,
        ]);
    }

    protected function actingAsRole(string $role = 'admin', array $attributes = []): User
    {
        $user = $this->makeUser($role, $attributes);
        $this->actingAs($user);

        return $user;
    }

    protected function makePatient(array $attributes = []): Patient
    {
        return Patient::create($attributes + ['name' => 'أحمد علي', 'sex' => 'male', 'age' => 30, 'phone' => '07701234567']);
    }

    /** Ends the current login completely (guard and session), so the next actingAs() starts clean. */
    protected function logoutNow(): void
    {
        auth()->logout();
        $this->flushSession();
    }

    /** Runs $callback with another clinic as the current one (to build its data), whoever is logged in. */
    protected function inClinic(Clinic $clinic, \Closure $callback): mixed
    {
        return ClinicContext::run($clinic->id, $callback);
    }
}
