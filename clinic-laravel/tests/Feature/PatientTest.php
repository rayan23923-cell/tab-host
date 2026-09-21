<?php

namespace Tests\Feature;

use App\Models\Patient;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class PatientTest extends TestCase
{
    use RefreshDatabase;

    public function test_creating_a_patient_assigns_a_file_number_and_validates_input(): void
    {
        $this->actingAsRole('reception');

        $this->post('/patients', ['name' => '', 'sex' => 'x'])->assertSessionHasErrors(['name', 'sex']);
        $this->post('/patients', ['name' => 'سارة محمد', 'sex' => 'female', 'marital_status' => 'married', 'phone' => 'abc'])->assertSessionHasErrors('phone');

        $response = $this->post('/patients', ['name' => 'سارة محمد', 'sex' => 'female', 'marital_status' => 'married', 'phone' => '0770 123 4567', 'age' => 28, 'is_pregnant' => 1]);

        $patient = Patient::firstWhere('name', 'سارة محمد');
        $response->assertRedirect(route('patients.show', $patient));
        $this->assertSame('P-'.str_pad((string) $patient->id, 5, '0', STR_PAD_LEFT), $patient->file_no);
        $this->assertTrue($patient->is_pregnant);
    }

    public function test_pregnancy_flag_is_dropped_for_male_patients(): void
    {
        $this->actingAsRole('admin');
        $this->post('/patients', ['name' => 'خالد', 'sex' => 'male', 'marital_status' => 'single', 'is_pregnant' => 1]);

        $this->assertFalse(Patient::firstWhere('name', 'خالد')->is_pregnant);
    }

    public function test_search_finds_by_name_phone_and_file_number_and_hides_archived(): void
    {
        $this->actingAsRole('admin');
        $a = $this->makePatient(['name' => 'ليلى حسن', 'phone' => '07801112222']);
        $this->makePatient(['name' => 'عمر يوسف', 'phone' => '07903334444']);
        $b = $this->makePatient(['name' => 'مؤرشف قديم', 'is_archived' => true]);

        $this->get('/patients?q='.urlencode('ليلى'))->assertSee('ليلى حسن')->assertDontSee('عمر يوسف');
        $this->get('/patients?q=0790333')->assertSee('عمر يوسف')->assertDontSee('ليلى حسن');
        $this->get('/patients?q='.$a->file_no)->assertSee('ليلى حسن');
        $this->get('/patients')->assertDontSee('مؤرشف قديم');
        $this->get('/patients?archived=1')->assertSee('مؤرشف قديم');
    }

    public function test_search_treats_wildcards_literally(): void
    {
        $this->actingAsRole('admin');
        $this->makePatient(['name' => 'رنا']);

        $this->get('/patients?q=%25')->assertDontSee('رنا');
    }

    public function test_archive_and_restore(): void
    {
        $this->actingAsRole('admin');
        $patient = $this->makePatient();

        $this->post(route('patients.archive', $patient))->assertRedirect(route('patients.index'));
        $this->assertTrue($patient->fresh()->is_archived);
        $this->post(route('patients.restore', $patient))->assertRedirect();
        $this->assertFalse($patient->fresh()->is_archived);
    }

    public function test_reception_cannot_archive(): void
    {
        $this->actingAsRole('reception');
        $this->post(route('patients.archive', $this->makePatient()))->assertForbidden();
    }

    public function test_the_patient_file_renders_every_section_for_an_admin(): void
    {
        $this->seed(DatabaseSeeder::class);
        $this->actingAsRole('admin');
        $patient = $this->makePatient(['allergies' => 'بنسلين', 'is_pregnant' => false]);

        $this->get(route('patients.show', $patient))
            ->assertOk()
            ->assertSee('مخطط الأسنان')->assertSee('الخطط والحسابات')->assertSee('الوصفات الطبية')->assertSee('الصور والأشعة والملفات')
            ->assertSee('تنبيه حساسية')->assertSee('بنسلين');
    }

    public function test_the_dental_chart_keeps_only_real_teeth_and_real_statuses(): void
    {
        $this->actingAsRole('doctor');
        $patient = $this->makePatient();

        $this->put(route('patients.clinical', $patient), [
            'dental_chart' => ['18' => 'caries', '46' => 'filled', '11' => 'healthy', '99' => 'caries'],
            'oral_examination' => ['gums' => 'attention', 'unknown_item' => 'healthy'],
            'diagnosis' => 'التهاب لثة',
        ])->assertRedirect();

        $patient->refresh();
        $this->assertSame(['18' => 'caries', '46' => 'filled'], $patient->dental_chart);
        $this->assertSame(['gums' => 'attention'], $patient->oral_examination);
        $this->assertSame('التهاب لثة', $patient->diagnosis);
    }

    public function test_an_invalid_tooth_status_is_rejected(): void
    {
        $this->actingAsRole('doctor');
        $patient = $this->makePatient();

        $this->put(route('patients.clinical', $patient), ['dental_chart' => ['18' => 'exploded']])->assertSessionHasErrors('dental_chart.18');
    }

    public function test_conditions_are_synced_and_new_ones_can_be_added(): void
    {
        $this->seed(DatabaseSeeder::class);
        $this->actingAsRole('doctor');
        $patient = $this->makePatient();
        $diabetes = \App\Models\MedicalCondition::firstWhere('name', 'السكري');

        $this->put(route('patients.clinical', $patient), ['conditions' => [$diabetes->id], 'new_condition' => 'حساسية اللاتكس']);

        $this->assertEqualsCanonicalizing(['السكري', 'حساسية اللاتكس'], $patient->conditions()->pluck('name')->all());

        $this->put(route('patients.clinical', $patient), ['conditions' => []]);
        $this->assertSame(0, $patient->conditions()->count());
    }
}
