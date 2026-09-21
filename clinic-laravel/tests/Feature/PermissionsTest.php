<?php

namespace Tests\Feature;

use App\Support\Permissions;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class PermissionsTest extends TestCase
{
    use RefreshDatabase;

    public function test_admin_can_open_every_administration_page(): void
    {
        $this->actingAsRole('admin');
        foreach (['/users', '/settings', '/activity', '/reports', '/services', '/expenses', '/drugs'] as $url) {
            $this->get($url)->assertOk();
        }
    }

    public function test_reception_cannot_reach_administration_or_clinical_updates(): void
    {
        $this->actingAsRole('reception');
        $patient = $this->makePatient();

        foreach (['/users', '/settings', '/activity', '/reports', '/expenses', '/drugs'] as $url) {
            $this->get($url)->assertForbidden();
        }
        $this->put(route('patients.clinical', $patient), ['diagnosis' => 'x'])->assertForbidden();
        $this->get('/patients')->assertOk();
        $this->get('/appointments')->assertOk();
    }

    public function test_accountant_sees_money_but_not_clinical_or_appointments(): void
    {
        $this->actingAsRole('accountant');
        $patient = $this->makePatient();

        $this->get('/reports')->assertOk();
        $this->get('/expenses')->assertOk();
        $this->get('/appointments')->assertForbidden();
        $this->put(route('patients.clinical', $patient), ['diagnosis' => 'x'])->assertForbidden();
        $this->post(route('prescriptions.store', $patient), [])->assertForbidden();
    }

    public function test_doctor_can_write_clinical_records_but_not_manage_users_or_money(): void
    {
        $this->actingAsRole('dentist');
        $patient = $this->makePatient();

        $this->put(route('patients.clinical', $patient), ['diagnosis' => 'تسوس'])->assertRedirect();
        $this->get('/users')->assertForbidden();
        $this->get('/reports')->assertForbidden();
        $this->post(route('payments.store', $patient), ['amount' => 1000, 'currency' => 'IQD', 'method' => 'cash', 'paid_on' => today()->toDateString()])->assertForbidden();
    }

    public function test_extra_permissions_add_to_a_role_and_a_disabled_user_has_none(): void
    {
        $user = $this->makeUser('reception', ['extra_permissions' => ['expenses.manage']]);

        $this->assertTrue(Permissions::has($user, 'expenses.manage'));
        $this->assertFalse(Permissions::has($user, 'users.manage'));

        $user->update(['is_active' => false]);
        $this->assertFalse(Permissions::has($user, 'patients.view'));
    }

    public function test_every_permission_used_by_the_routes_is_defined(): void
    {
        $routes = collect(app('router')->getRoutes()->getRoutes())
            ->flatMap(fn ($r) => collect($r->gatherMiddleware())->filter(fn ($m) => is_string($m) && str_starts_with($m, 'can:'))->map(fn ($m) => substr($m, 4)));

        foreach ($routes->unique() as $permission) {
            $this->assertArrayHasKey($permission, Permissions::ALL, "Route uses undefined permission $permission");
        }
    }
}
