<?php

namespace App\Console\Commands;

use App\Models\Clinic;
use App\Models\User;
use Illuminate\Console\Command;
use Illuminate\Support\Str;

class CreateAdmin extends Command
{
    protected $signature = 'clinic:admin {email : اسم الدخول} {name=المدير : الاسم} {--clinic= : رقم العيادة (اختياري إن وُجدت عيادة واحدة)} {--password= : كلمة المرور (وإلا تُولَّد عشوائياً)}';

    protected $description = 'ينشئ مدير عيادة (أو يعيد تعيين كلمة مرور مدير موجود) ويعرض كلمة المرور المؤقتة مرة واحدة';

    public function handle(): int
    {
        $clinic = $this->option('clinic') ? Clinic::find($this->option('clinic')) : (Clinic::count() === 1 ? Clinic::first() : null);
        if (! $clinic) {
            $this->error('حدّد العيادة بالخيار --clinic=رقم (توجد عدة عيادات أو الرقم غير صحيح).');

            return self::FAILURE;
        }
        $password = $this->option('password') ?: Str::password(16, symbols: false);
        if (strlen($password) < 10) {
            $this->error('كلمة المرور يجب ألا تقل عن 10 أحرف.');

            return self::FAILURE;
        }
        if (($existing = User::where('email', $this->argument('email'))->first()) && $existing->clinic_id !== $clinic->id) {
            $this->error('هذا البريد مستخدم في عيادة أخرى.');

            return self::FAILURE;
        }

        $user = User::updateOrCreate(
            ['email' => $this->argument('email')],
            ['name' => $this->argument('name'), 'password' => $password, 'role' => 'admin', 'clinic_id' => $clinic->id, 'is_active' => true, 'must_change_password' => true],
        );

        $this->info("مدير العيادة «{$clinic->name}»: {$user->email}");
        $this->line("كلمة المرور المؤقتة: {$password}");
        $this->line('سيُطلب تغييرها عند أول دخول.');

        return self::SUCCESS;
    }
}
