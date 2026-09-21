<?php

namespace Tests\Feature;

use App\Models\ActivityLog;
use App\Models\Setting;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class UserAdminTest extends TestCase
{
    use RefreshDatabase;

    public function test_a_new_user_must_change_the_temporary_password(): void
    {
        $this->actingAsRole('admin');

        $this->post('/users', ['name' => 'موظفة', 'email' => 'new@clinic.test', 'role' => 'reception', 'is_active' => 1, 'password' => 'Temp-Password-1', 'password_confirmation' => 'Temp-Password-1'])->assertRedirect(route('users.index'));

        $user = User::firstWhere('email', 'new@clinic.test');
        $this->assertTrue($user->must_change_password);
        $this->assertNotSame('Temp-Password-1', $user->password, 'stored hashed');
    }

    public function test_weak_passwords_and_duplicate_emails_are_rejected(): void
    {
        $admin = $this->actingAsRole('admin');

        $this->post('/users', ['name' => 'x', 'email' => 'w@clinic.test', 'role' => 'reception', 'password' => 'short', 'password_confirmation' => 'short'])->assertSessionHasErrors('password');
        $this->post('/users', ['name' => 'x', 'email' => $admin->email, 'role' => 'reception', 'password' => 'Temp-Password-1', 'password_confirmation' => 'Temp-Password-1'])->assertSessionHasErrors('email');
        $this->post('/users', ['name' => 'x', 'email' => 'r@clinic.test', 'role' => 'superuser', 'password' => 'Temp-Password-1', 'password_confirmation' => 'Temp-Password-1'])->assertSessionHasErrors('role');
    }

    public function test_the_last_active_admin_cannot_be_demoted_or_disabled(): void
    {
        $admin = $this->actingAsRole('admin');
        $payload = ['name' => $admin->name, 'email' => $admin->email, 'role' => 'reception', 'is_active' => 1];

        $this->put(route('users.update', $admin), $payload)->assertSessionHas('error');
        $this->assertSame('admin', $admin->fresh()->role);
        $this->put(route('users.update', $admin), ['role' => 'admin', 'name' => $admin->name, 'email' => $admin->email])->assertSessionHas('error');
        $this->assertTrue($admin->fresh()->is_active);
    }

    public function test_another_admin_can_be_demoted_when_a_second_admin_remains(): void
    {
        $me = $this->actingAsRole('admin');
        $other = $this->makeUser('admin');

        $this->put(route('users.update', $other), ['name' => $other->name, 'email' => $other->email, 'role' => 'doctor', 'is_active' => 1])->assertRedirect(route('users.index'));
        $this->assertSame('doctor', $other->fresh()->role);
        $this->assertSame('admin', $me->fresh()->role);
    }

    public function test_extra_permissions_are_saved_without_duplicating_the_role_defaults(): void
    {
        $this->actingAsRole('admin');
        $user = $this->makeUser('reception');

        $this->put(route('users.update', $user), ['name' => $user->name, 'email' => $user->email, 'role' => 'reception', 'is_active' => 1, 'extra_permissions' => ['expenses.manage', 'patients.view']]);

        $this->assertSame(['expenses.manage'], $user->fresh()->extra_permissions);
    }

    public function test_reset_password_shows_a_temporary_password_once_and_forces_a_change(): void
    {
        $this->actingAsRole('admin');
        $user = $this->makeUser('reception');

        $response = $this->post(route('users.reset-password', $user));

        $response->assertRedirect(route('users.index'))->assertSessionHas('temporary_password');
        $temporary = session('temporary_password')['password'];
        $this->assertTrue(\Illuminate\Support\Facades\Hash::check($temporary, $user->fresh()->password));
        $this->assertTrue($user->fresh()->must_change_password);
        $this->assertFalse(ActivityLog::where('description', 'like', '%'.$temporary.'%')->exists(), 'the password must never reach the log');
    }

    public function test_settings_and_the_activity_log(): void
    {
        $this->actingAsRole('admin');

        $this->put('/settings', ['clinic_name' => 'عيادة النور', 'default_appointment_minutes' => 20, 'usd_rate' => 1480])->assertRedirect();
        Setting::flush();
        $this->assertSame('عيادة النور', clinic('clinic_name'));
        $this->get('/activity')->assertOk()->assertSee('settings.update');
        $this->get('/')->assertSee('عيادة النور');
        $this->put('/settings', ['clinic_name' => '', 'default_appointment_minutes' => 1, 'usd_rate' => 0])->assertSessionHasErrors(['clinic_name', 'default_appointment_minutes', 'usd_rate']);
    }

    public function test_the_admin_command_creates_an_admin_and_refuses_weak_passwords(): void
    {
        $this->artisan('clinic:admin', ['email' => 'root@clinic.test', '--password' => 'short'])->assertFailed();
        $this->artisan('clinic:admin', ['email' => 'root@clinic.test', '--password' => 'Long-Enough-Pass-1'])->assertSuccessful();

        $admin = User::firstWhere('email', 'root@clinic.test');
        $this->assertSame('admin', $admin->role);
        $this->assertTrue($admin->must_change_password);
    }
}
