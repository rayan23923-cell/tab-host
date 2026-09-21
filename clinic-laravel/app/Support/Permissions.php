<?php

namespace App\Support;

use App\Models\User;

/**
 * Role based permissions. The Flutter app kept a long list of per-tab feature switches per role; here every
 * capability is one key, roles get a sensible default set, and an administrator can grant extra keys to a
 * single user (users.extra_permissions).
 */
final class Permissions
{
    public const ROLES = [
        'admin' => 'مدير النظام',
        'doctor' => 'طبيب',
        'dentist' => 'طبيب أسنان',
        'reception' => 'استقبال',
        'accountant' => 'محاسب',
    ];

    /** permission key => Arabic label */
    public const ALL = [
        'patients.view' => 'عرض المرضى',
        'patients.create' => 'تسجيل مريض جديد',
        'patients.edit' => 'تعديل بيانات المريض',
        'patients.archive' => 'أرشفة المرضى',
        'patients.clinical' => 'السجل السريري (مخطط الأسنان والفحص)',
        'appointments.manage' => 'إدارة المواعيد',
        'queue.manage' => 'إدارة قائمة الانتظار',
        'plans.view' => 'عرض خطط العلاج والحسابات',
        'plans.manage' => 'إنشاء خطط العلاج',
        'payments.manage' => 'تسجيل الدفعات',
        'prescriptions.manage' => 'الوصفات الطبية',
        'drugs.manage' => 'قائمة الأدوية',
        'files.manage' => 'صور وأشعة وملفات المريض',
        'followups.manage' => 'المتابعات',
        'services.manage' => 'قائمة الخدمات والأسعار',
        'expenses.manage' => 'مصروفات العيادة',
        'reports.view' => 'التقارير المالية',
        'users.manage' => 'إدارة المستخدمين',
        'settings.manage' => 'إعدادات العيادة',
        'logs.view' => 'سجل النشاط',
    ];

    private const DOCTOR = [
        'patients.view', 'patients.create', 'patients.edit', 'patients.clinical', 'appointments.manage',
        'queue.manage', 'plans.view', 'plans.manage', 'prescriptions.manage', 'drugs.manage', 'files.manage',
        'followups.manage',
    ];

    private const ROLE_MAP = [
        'doctor' => self::DOCTOR,
        'dentist' => self::DOCTOR,
        'reception' => [
            'patients.view', 'patients.create', 'patients.edit', 'appointments.manage', 'queue.manage',
            'plans.view', 'payments.manage', 'files.manage', 'followups.manage',
        ],
        'accountant' => [
            'patients.view', 'plans.view', 'payments.manage', 'services.manage', 'expenses.manage', 'reports.view',
        ],
    ];

    public static function forRole(string $role): array
    {
        return $role === 'admin' ? array_keys(self::ALL) : (self::ROLE_MAP[$role] ?? []);
    }

    public static function has(?User $user, string $permission): bool
    {
        if (! $user || ! $user->is_active) {
            return false;
        }

        return in_array($permission, self::forRole($user->role), true)
            || in_array($permission, $user->extra_permissions ?? [], true);
    }

    public static function isDoctor(string $role): bool
    {
        return in_array($role, ['doctor', 'dentist'], true);
    }
}
