<?php

namespace App\Console\Commands;

use App\Models\User;
use App\Support\Permissions;
use Illuminate\Console\Command;
use Illuminate\Support\Str;

class CreateSuperAdmin extends Command
{
    protected $signature = 'clinic:super {email : اسم الدخول} {name=المدير العام : الاسم} {--password= : كلمة المرور (وإلا تُولَّد عشوائياً)}';

    protected $description = 'ينشئ المدير العام الذي يفعّل العيادات ويعطّلها (لا يرى بيانات أي مريض)';

    public function handle(): int
    {
        $password = $this->option('password') ?: Str::password(16, symbols: false);
        if (strlen($password) < 10) {
            $this->error('كلمة المرور يجب ألا تقل عن 10 أحرف.');

            return self::FAILURE;
        }
        if (($existing = User::where('email', $this->argument('email'))->first()) && $existing->role !== Permissions::SUPER_ADMIN) {
            $this->error('هذا البريد مستخدم لموظف في عيادة.');

            return self::FAILURE;
        }

        $user = User::updateOrCreate(
            ['email' => $this->argument('email')],
            ['name' => $this->argument('name'), 'password' => $password, 'role' => Permissions::SUPER_ADMIN, 'clinic_id' => null, 'is_active' => true, 'must_change_password' => true],
        );

        $this->info("المدير العام: {$user->email}");
        $this->line("كلمة المرور المؤقتة: {$password}");
        $this->line('سيُطلب تغييرها عند أول دخول.');

        return self::SUCCESS;
    }
}
