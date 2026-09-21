<?php

namespace App\Http\Controllers;

use App\Models\ActivityLog;
use App\Models\MedicalCondition;
use App\Models\Patient;
use App\Support\ClinicContext;
use App\Support\Dental;
use Illuminate\Http\Request;
use Illuminate\Validation\Rule;

/** The clinical record: dental chart, oral examination and the medical/oral conditions of a patient. */
class PatientClinicalController extends Controller
{
    public function update(Request $request, Patient $patient)
    {
        $data = $request->validate([
            'dental_chart' => 'nullable|array',
            'dental_chart.*' => ['string', Rule::in(array_keys(Dental::STATUSES))],
            'oral_examination' => 'nullable|array',
            'oral_examination.*' => ['string', Rule::in(array_keys(Dental::EXAM_STATES))],
            'chief_complaint' => 'nullable|string|max:3000',
            'diagnosis' => 'nullable|string|max:3000',
            'additional_exam_notes' => 'nullable|string|max:3000',
            'conditions' => 'nullable|array',
            'conditions.*' => ['integer', ClinicContext::exists('medical_conditions')],
            'new_condition' => 'nullable|string|max:120',
        ]);

        // Only real FDI tooth numbers are kept, and "healthy" is the default so it is not stored.
        $teeth = array_map('strval', Dental::teeth());
        $chart = collect($data['dental_chart'] ?? [])
            ->filter(fn ($status, $tooth) => in_array((string) $tooth, $teeth, true) && $status !== 'healthy')
            ->all();
        $exam = collect($data['oral_examination'] ?? [])
            ->filter(fn ($state, $item) => array_key_exists($item, Dental::EXAM_ITEMS))
            ->all();

        $patient->update([
            'dental_chart' => $chart,
            'oral_examination' => $exam,
            'chief_complaint' => $data['chief_complaint'] ?? null,
            'diagnosis' => $data['diagnosis'] ?? null,
            'additional_exam_notes' => $data['additional_exam_notes'] ?? null,
        ]);

        $ids = collect($data['conditions'] ?? []);
        if (filled($data['new_condition'] ?? null)) {
            $created = MedicalCondition::firstOrCreate(['name' => trim($data['new_condition']), 'type' => 'general']);
            $ids->push($created->id);
        }
        $patient->conditions()->sync($ids->unique()->mapWithKeys(fn ($id) => [$id => ['added_at' => now()]])->all());

        ActivityLog::record('patient.clinical', $patient, 'تحديث السجل السريري للمريض '.$patient->name);

        return redirect()->to(route('patients.show', $patient).'#clinical')->with('success', 'تم حفظ السجل السريري.');
    }
}
