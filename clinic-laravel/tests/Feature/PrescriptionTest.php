<?php

namespace Tests\Feature;

use App\Models\Drug;
use App\Models\Prescription;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class PrescriptionTest extends TestCase
{
    use RefreshDatabase;

    public function test_a_prescription_is_saved_with_its_items_in_order_and_can_be_shown(): void
    {
        $doctor = $this->actingAsRole('doctor');
        $patient = $this->makePatient();
        Drug::create(['name' => 'أموكسيسيلين 500 ملغ']);

        $this->post(route('prescriptions.store', $patient), [
            'prescribed_on' => today()->toDateString(),
            'items' => [
                ['drug_name' => 'أموكسيسيلين 500 ملغ', 'dose' => 'كبسولة', 'frequency' => 'ثلاث مرات', 'duration' => '5 أيام'],
                ['drug_name' => 'باراسيتامول', 'instructions' => 'عند الألم'],
            ],
        ])->assertRedirect();

        $rx = Prescription::first();
        $this->assertSame($doctor->id, $rx->doctor_id);
        $this->assertSame(['أموكسيسيلين 500 ملغ', 'باراسيتامول'], $rx->items->pluck('drug_name')->all());
        $this->assertNotNull($rx->items->first()->drug_id);
        $this->assertNull($rx->items->last()->drug_id);
        $this->get(route('prescriptions.show', $rx))->assertOk()->assertSee('أموكسيسيلين 500 ملغ')->assertSee($patient->name);
    }

    public function test_a_prescription_needs_a_drug_name(): void
    {
        $this->actingAsRole('doctor');
        $patient = $this->makePatient();

        $this->post(route('prescriptions.store', $patient), ['prescribed_on' => today()->toDateString()])->assertSessionHasErrors('items');
        $this->post(route('prescriptions.store', $patient), ['prescribed_on' => today()->toDateString(), 'items' => [['drug_name' => '']]])->assertSessionHasErrors('items.0.drug_name');
    }

    public function test_a_pregnant_patient_gets_a_warning_for_flagged_drugs(): void
    {
        $this->actingAsRole('doctor');
        $patient = $this->makePatient(['sex' => 'female', 'is_pregnant' => true]);
        Drug::create(['name' => 'إيبوبروفين', 'pregnancy_warning' => true]);
        Drug::create(['name' => 'باراسيتامول', 'pregnancy_warning' => false]);

        $this->post(route('prescriptions.store', $patient), ['prescribed_on' => today()->toDateString(), 'items' => [['drug_name' => 'إيبوبروفين'], ['drug_name' => 'باراسيتامول']]])
            ->assertSessionHas('warning');
        $this->assertStringContainsString('إيبوبروفين', session('warning'));
        $this->assertStringNotContainsString('باراسيتامول', session('warning'));
    }

    public function test_the_drug_list_can_be_managed(): void
    {
        $this->actingAsRole('doctor');

        $this->post('/drugs', ['name' => 'ديكلوفيناك', 'category' => 'مسكن', 'pregnancy_warning' => 1, 'is_active' => 1])->assertRedirect(route('drugs.index'));
        $drug = Drug::first();
        $this->assertTrue($drug->pregnancy_warning);
        $this->get('/drugs?q=ديكلو')->assertOk()->assertSee('ديكلوفيناك');
        $this->put(route('drugs.update', $drug), ['name' => 'ديكلوفيناك 50', 'is_active' => 1])->assertRedirect();
        $this->assertFalse($drug->fresh()->pregnancy_warning);
        $this->get(route('prescriptions.create', $this->makePatient()))->assertOk();
    }
}
