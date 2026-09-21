<?php

namespace Tests\Feature;

use App\Models\Payment;
use App\Models\Service;
use App\Models\TreatmentPlan;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class BillingTest extends TestCase
{
    use RefreshDatabase;

    private function planFor($patient, array $items = null)
    {
        $items ??= [
            ['name' => 'حشوة', 'tooth_id' => '16', 'cost' => 50000, 'expense' => 10000, 'doctor_percentage' => 30],
            ['name' => 'خلع', 'tooth_id' => '38', 'cost' => 25000],
        ];
        $this->post(route('plans.store', $patient), ['title' => 'خطة أولى', 'planned_on' => today()->toDateString(), 'items' => $items])->assertSessionHasNoErrors();

        return TreatmentPlan::latest('id')->first();
    }

    public function test_a_plan_is_created_with_items_and_its_total(): void
    {
        $this->actingAsRole('doctor');
        $patient = $this->makePatient();

        $plan = $this->planFor($patient);

        $this->assertSame(2, $plan->items()->count());
        $this->assertEquals(75000, $plan->total());
        $this->assertEquals(['16', '38'], $plan->tooth_ids);
        $this->assertEquals(75000, $patient->totalCharges());
    }

    public function test_a_plan_needs_at_least_one_valid_item(): void
    {
        $this->actingAsRole('doctor');
        $patient = $this->makePatient();

        $this->post(route('plans.store', $patient), ['title' => 'فارغة', 'planned_on' => today()->toDateString()])->assertSessionHasErrors('items');
        $this->post(route('plans.store', $patient), ['title' => 'x', 'planned_on' => today()->toDateString(), 'items' => [['name' => 'a', 'cost' => -5]]])->assertSessionHasErrors('items.0.cost');
        $this->post(route('plans.store', $patient), ['title' => 'x', 'planned_on' => today()->toDateString(), 'items' => [['name' => 'a', 'cost' => 5, 'doctor_percentage' => 150]]])->assertSessionHasErrors('items.0.doctor_percentage');
    }

    public function test_dinar_and_dollar_payments_reduce_the_balance_in_dinar(): void
    {
        $this->actingAsRole('admin');
        $patient = $this->makePatient();
        $this->planFor($patient);

        $this->post(route('payments.store', $patient), ['amount' => 25000, 'currency' => 'IQD', 'method' => 'cash', 'paid_on' => today()->toDateString()])->assertSessionHasNoErrors();
        $this->post(route('payments.store', $patient), ['amount' => 10, 'currency' => 'USD', 'exchange_rate' => 1400, 'method' => 'card', 'paid_on' => today()->toDateString()])->assertSessionHasNoErrors();

        $usd = Payment::where('currency', 'USD')->first();
        $this->assertEquals(14000, $usd->amount);
        $this->assertEquals(10, $usd->original_amount);
        $this->assertEquals(75000 - 25000 - 14000, $patient->balance());
    }

    public function test_a_dollar_payment_without_a_rate_uses_the_clinic_setting(): void
    {
        $this->actingAsRole('admin');
        $patient = $this->makePatient();
        \App\Models\Setting::put('usd_rate', '1450');

        $this->post(route('payments.store', $patient), ['amount' => 2, 'currency' => 'USD', 'method' => 'cash', 'paid_on' => today()->toDateString()]);

        $this->assertEquals(2900, Payment::first()->amount);
    }

    public function test_payment_validation(): void
    {
        $this->actingAsRole('admin');
        $patient = $this->makePatient();
        $other = $this->makePatient(['name' => 'مريض آخر']);
        $planOfOther = $this->planFor($other);

        $base = ['currency' => 'IQD', 'method' => 'cash', 'paid_on' => today()->toDateString()];
        $this->post(route('payments.store', $patient), $base + ['amount' => 0])->assertSessionHasErrors('amount');
        $this->post(route('payments.store', $patient), $base + ['amount' => -5])->assertSessionHasErrors('amount');
        $this->post(route('payments.store', $patient), array_merge($base, ['amount' => 100, 'paid_on' => today()->addDay()->toDateString()]))->assertSessionHasErrors('paid_on');
        $this->post(route('payments.store', $patient), $base + ['amount' => 100, 'treatment_plan_id' => $planOfOther->id])->assertSessionHasErrors('treatment_plan_id');
    }

    public function test_items_move_the_plan_through_its_statuses(): void
    {
        $this->actingAsRole('doctor');
        $plan = $this->planFor($this->makePatient());
        [$first, $second] = $plan->items;

        $this->patch(route('plans.items.toggle', $first));
        $this->assertSame('in_progress', $plan->fresh()->status);
        $this->patch(route('plans.items.toggle', $second));
        $this->assertSame('completed', $plan->fresh()->status);
        $this->patch(route('plans.items.toggle', $first));
        $this->assertSame('in_progress', $plan->fresh()->status);
        $this->patch(route('plans.items.toggle', $second));
        $this->assertSame('planned', $plan->fresh()->status);
    }

    public function test_a_plan_with_payments_cannot_be_deleted(): void
    {
        $this->actingAsRole('admin');
        $patient = $this->makePatient();
        $plan = $this->planFor($patient);
        $this->post(route('payments.store', $patient), ['amount' => 1000, 'currency' => 'IQD', 'method' => 'cash', 'paid_on' => today()->toDateString(), 'treatment_plan_id' => $plan->id]);

        $this->delete(route('plans.destroy', $plan))->assertSessionHas('error');
        $this->assertNotNull($plan->fresh());

        Payment::query()->delete();
        $this->delete(route('plans.destroy', $plan))->assertRedirect();
        $this->assertNull($plan->fresh());
    }

    public function test_doctor_share_is_a_percentage_of_the_price_minus_the_clinic_expense(): void
    {
        $this->actingAsRole('admin');
        $plan = $this->planFor($this->makePatient());

        $this->assertEquals(12000, $plan->items->first()->doctorShare()); // (50000-10000) * 30%
        $this->assertEquals(0, $plan->items->last()->doctorShare());
    }

    public function test_plan_receipt_and_report_pages_render(): void
    {
        $this->actingAsRole('admin');
        $patient = $this->makePatient();
        $plan = $this->planFor($patient);
        $this->patch(route('plans.items.toggle', $plan->items->first()));
        $this->post(route('payments.store', $patient), ['amount' => 20000, 'currency' => 'IQD', 'method' => 'cash', 'paid_on' => today()->toDateString()]);
        $payment = Payment::first();

        $this->get(route('plans.show', $plan))->assertOk()->assertSee('خطة أولى');
        $this->get(route('payments.receipt', $payment))->assertOk()->assertSee('إيصال استلام');
        $this->get('/reports')->assertOk()->assertSee(money(20000));
        $this->get(route('patients.show', $patient))->assertOk()->assertSee(money(55000));
    }

    public function test_the_service_catalogue_and_expenses(): void
    {
        $this->actingAsRole('accountant');

        $this->post('/services', ['name' => 'تقويم', 'cost' => 900000, 'expense' => 100000, 'doctor_percentage' => 40, 'is_active' => 1])->assertRedirect(route('services.index'));
        $this->assertSame('تقويم', Service::first()->name);
        $this->post('/expenses', ['description' => 'إيجار', 'amount' => 500000, 'spent_on' => today()->toDateString(), 'category' => 'rent', 'method' => 'cash'])->assertRedirect(route('expenses.index'));
        $this->post('/expenses', ['description' => 'x', 'amount' => 5, 'spent_on' => today()->toDateString(), 'category' => 'bogus', 'method' => 'cash'])->assertSessionHasErrors('category');
        $this->get('/expenses')->assertOk()->assertSee('إيجار');
        $this->get('/reports')->assertOk();
    }
}
