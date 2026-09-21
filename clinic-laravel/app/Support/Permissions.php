<?php

namespace App\Support;

use App\Models\User;

/**
 * Role based permissions. Every capability is one key, roles get a sensible default set, and a clinic's
 * administrator can grant extra keys to a single user (users.extra_permissions).
 *
 * The super admin belongs to no clinic: they create, activate and deactivate clinics and read the system-wide
 * activity log, and nothing else. In particular they cannot open a patient record.
 */
final class Permissions
{
    public const SUPER_ADMIN = 'super_admin';

    /** Roles a clinic's administrator can give to the clinic's staff. */
    public const ROLES = [
        'admin' => 'مدير العيادة',
        'doctor' => 'طبيب',
        'dentist' => 'طبيب أسنان',
        'reception' => 'استقبال',
        'accountant' => 'محاسب',
    ];

    /** permission key => Arabic label (clinic level) */
    public const CLINIC = [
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
        'users.manage' => 'إدارة مستخدمي العيادة',
        'settings.manage' => 'إعدادات العيادة',
        'logs.view' => 'سجل النشاط',
    ];

    /** Every permission, including the system-level one that only the super admin can hold. */
    public const ALL = self::CLINIC + ['clinics.manage' => 'إدارة العيادات وتفعيلها'];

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
        self::SUPER_ADMIN => ['clinics.manage', 'logs.view'],
    ];

    public static function forRole(string $role): array
    {
        return $role === 'admin' ? array_keys(self::CLINIC) : (self::ROLE_MAP[$role] ?? []);
    }

    public static function has(?User $user, string $permission): bool
    {
        if (! $user || ! $user->is_active) {
            return false;
        }
        // Staff of a deactivated clinic can do nothing until the super admin reactivates it.
        if ($user->clinic_id && ! $user->clinic?->is_active) {
            return false;
        }
        // The system-level permission belongs to the super admin role alone: never via extras, never to a clinic user.
        if ($permission === 'clinics.manage') {
            return $user->role === self::SUPER_ADMIN;
        }

        return in_array($permission, self::forRole($user->role), true)
            || in_array($permission, $user->extra_permissions ?? [], true);
    }

    public static function isDoctor(string $role): bool
    {
        return in_array($role, ['doctor', 'dentist'], true);
    }
}
