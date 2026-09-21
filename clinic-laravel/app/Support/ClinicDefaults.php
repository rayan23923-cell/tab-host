<?php

namespace App\Support;

use App\Models\Clinic;
use App\Models\Drug;
use App\Models\MedicalCondition;
use App\Models\Service;

/**
 * Starting reference data for a clinic (conditions, sample drugs and services, the clinic name). It only saves typing:
 * the clinic can edit or delete all of it.
 */
final class ClinicDefaults
{
    public static function seed(Clinic $clinic): void
    {
        ClinicContext::run($clinic->id, function () use ($clinic) {
            $general = ['السكري', 'ارتفاع ضغط الدم', 'أمراض القلب', 'أمراض الكلى', 'أمراض الكبد', 'الربو', 'اضطرابات النزف والتخثر', 'فقر الدم', 'الصرع', 'أمراض الغدة الدرقية', 'التهاب المفاصل', 'التدخين'];
            $oral = ['نزف اللثة', 'التهاب اللثة', 'جفاف الفم', 'صرير الأسنان', 'حساسية الأسنان', 'رائحة الفم', 'قروح متكررة', 'صعوبة فتح الفم'];
            foreach ($general as $name) {
                MedicalCondition::firstOrCreate(['name' => $name, 'type' => 'general']);
            }
            foreach ($oral as $name) {
                MedicalCondition::firstOrCreate(['name' => $name, 'type' => 'oral']);
            }

            $drugs = [
                ['أموكسيسيلين 500 ملغ', 'مضاد حيوي', 'كبسولة كل 8 ساعات بعد الأكل لمدة 5 أيام', false],
                ['أوغمنتين 1 غ', 'مضاد حيوي', 'حبة كل 12 ساعة مع الطعام', false],
                ['ميترونيدازول 500 ملغ', 'مضاد حيوي', 'حبة كل 8 ساعات بعد الأكل. تجنّب الكحول', true],
                ['إيبوبروفين 400 ملغ', 'مسكن', 'حبة كل 8 ساعات عند الألم بعد الأكل', true],
                ['باراسيتامول 500 ملغ', 'مسكن', 'حبة كل 6 ساعات عند الحاجة', false],
                ['غسول كلورهيكسيدين 0.12%', 'غسول فم', 'مضمضة مرتين يومياً لمدة أسبوع', true],
            ];
            foreach ($drugs as [$name, $category, $instructions, $pregnancy]) {
                Drug::firstOrCreate(['name' => $name], ['category' => $category, 'instructions' => $instructions, 'pregnancy_warning' => $pregnancy]);
            }

            $services = [
                ['كشف واستشارة', 10000, 0, 0], ['حشوة تجميلية', 40000, 8000, 30], ['علاج عصب', 120000, 20000, 35],
                ['خلع سن', 25000, 2000, 30], ['تنظيف وتلميع', 30000, 3000, 30], ['تبييض الأسنان', 150000, 40000, 30],
            ];
            foreach ($services as [$name, $cost, $expense, $pct]) {
                Service::firstOrCreate(['name' => $name], ['cost' => $cost, 'expense' => $expense, 'doctor_percentage' => $pct]);
            }

            \App\Models\Setting::put('clinic_name', $clinic->name);
            if ($clinic->phone) {
                \App\Models\Setting::put('clinic_phone', $clinic->phone);
            }
            if ($clinic->address) {
                \App\Models\Setting::put('clinic_address', $clinic->address);
            }
        });
    }
}
