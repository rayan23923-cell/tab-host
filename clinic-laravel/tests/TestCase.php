<?php

namespace Tests;

use App\Models\Patient;
use App\Models\Setting;
use App\Models\User;
use Illuminate\Foundation\Testing\TestCase as BaseTestCase;

abstract class TestCase extends BaseTestCase
{
    protected function setUp(): void
    {
        parent::setUp();
        Setting::flush();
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
}
